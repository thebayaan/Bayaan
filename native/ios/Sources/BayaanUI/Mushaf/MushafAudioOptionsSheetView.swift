import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Playback Settings Sheet (`MushafPlayerOptionsSheet.tsx` 1:1)

/// Exact `origin/develop/components/sheets/MushafPlayerOptionsSheet.tsx` port:
/// - Edge-to-edge `BayaanActionSheetContainer`, left-aligned `"Playback Settings"` (`Manrope-Bold @ms(20)`)
/// - Section 1: `"Select Range"` with expandable `"Starting Verse"` & `"Ending Verse"` Surah/Ayah accordions
/// - Section 2: `"Reciter"` navigation row opening inline reciter picker
/// - Section 3: `"Play speed"` 8 full-pill chips (`0.25x`, `0.5x`, `0.75x`, `1x`, `1.25x`, `1.5x`, `1.75x`, `2x`)
/// - Section 4: `"Play each verse"` 4 equal-flex pills (`1 time`, `2 times`, `3 times`, `Loop`)
/// - Section 5: `"Play the range"` 4 equal-flex pills (`1 time`, `2 times`, `3 times`, `Loop`)
/// - Sticky monochrome `"▶ Play"` footer pinned outside scroll.
private struct PlaybackOptionsScrollHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

public struct MushafAudioOptionsSheetView: View {
    @State private var viewActions = BayaanViewActions()
    @Environment(\.bayaanLanguage) private var envLanguage
    @Bindable public var store: MushafReaderStore

    private enum ExpandedAccordion: Equatable {
        case startVerse
        case endVerse
    }

    private enum VersePickStep: Equatable {
        case surahList
        case ayahGrid(UInt16)
    }

    @State private var startSurah: UInt16 = 1
    @State private var startAyah: UInt16 = 1
    @State private var endSurah: UInt16 = 1
    @State private var endAyah: UInt16 = 7
    /// Repeat count: `1`, `2`, `3`, or `0` (Loop).
    @State private var verseRepeat: Int = 1
    @State private var rangeRepeat: Int = 1
    @State private var expandedSection: ExpandedAccordion? = nil
    @State private var startPickStep: VersePickStep = .surahList
    @State private var endPickStep: VersePickStep = .surahList
    @State private var selectedReciterId: String? = nil
    /// The recording (`CatalogRewayatStream.id`) of the chosen reciter; a reciter can have several.
    @State private var selectedRewayatId: String? = nil
    @State private var pickedReciterName: String? = nil
    @State private var showsReciterPicker = false
    @State private var scrollContentHeight: CGFloat = 0
    @State private var numbering: PlaybackRangeNumbering

    public init(store: MushafReaderStore) {
        self.store = store
        _numbering = State(initialValue: PlaybackRangeNumbering(rewayah: store.rewayah, engine: store.engine))
    }

    private var activeLanguage: LanguageCode {
        envLanguage == .en ? store.language : envLanguage
    }

    private var isRTL: Bool {
        store.engine.isLanguageRTL(activeLanguage)
    }

    private func t(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        if !val.isEmpty && val != key {
            return val
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func t(
        _ key: String,
        params: [TranslationParam],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        let val = store.engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
        if !val.isEmpty && val != key {
            return val
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func localizedDigits(_ raw: String) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: raw)
    }

    private func repeatCountLabel(_ count: Int) -> String {
        if count == 0 {
            return t("sheets:repeat.loop", fallbackEn: "Loop", fallbackAr: "بلا توقف")
        }
        let raw = store.engine.translatePlural(
            key: "sheets:repeat.times",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: "\(count)")]
        )
        if !raw.isEmpty && raw != "sheets:repeat.times" {
            return localizedDigits(raw)
        }
        if isRTL {
            switch count {
            case 1: return "مرة"
            case 2: return "مرتان"
            default: return "\(localizedDigits("\(count)")) مرات"
            }
        }
        return count == 1 ? "1 time" : "\(count) times"
    }

    private var repeatOptions: [(value: Int, label: String)] {
        [1, 2, 3, 0].map { ($0, repeatCountLabel($0)) }
    }

    private func formatSpeed(_ rate: Float) -> String {
        let numStr: String = {
            switch rate {
            case 0.25: return "0.25"
            case 0.5: return "0.5"
            case 0.75: return "0.75"
            case 1.0: return "1"
            case 1.25: return "1.25"
            case 1.5: return "1.5"
            case 1.75: return "1.75"
            case 2.0: return "2"
            default: return "\(rate)"
            }
        }()
        return t(
            "sheets:playbackSpeed.speed",
            params: [TranslationParam(key: "speed", value: numStr)],
            fallbackEn: "\(numStr)x",
            fallbackAr: "\(localizedDigits(numStr))×"
        )
    }

    private func surahName(for surahId: UInt16) -> String {
        if let found = store.surahs.first(where: { $0.id == surahId }) {
            let preferred = isRTL ? found.nameArabic : found.name
            if !preferred.isEmpty { return preferred }
            if !found.name.isEmpty { return found.name }
        }
        return t(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(surahId)")],
            fallbackEn: "Surah \(surahId)",
            fallbackAr: "سورة \(localizedDigits("\(surahId)"))"
        )
    }

    private var allSurahs: [(id: UInt16, name: String, ayahCount: UInt16)] {
        if !store.surahs.isEmpty {
            return store.surahs.map { s in
                let label = isRTL ? (s.nameArabic.isEmpty ? s.name : s.nameArabic) : s.name
                return (s.id, label, s.versesCount)
            }
        }
        return (1...114).map { id in
            let sid = UInt16(id)
            return (sid, surahName(for: sid), QuranCatalog.verseCount(forSurah: sid))
        }
    }

    private var canPlay: Bool {
        selectedReciterId != nil
    }

    private var selectedReciterLabel: String {
        let placeholder = t("sheets:selectReciter.title", fallbackEn: "Select Reciter", fallbackAr: "اختيار القارئ")
        guard let selectedReciterId, !selectedReciterId.isEmpty else {
            return placeholder
        }
        let found = store.availableReciters.first(where: { $0.reciterId == selectedReciterId })
        let resolved = store.reciterDisplayName(
            for: selectedReciterId,
            fallbackName: pickedReciterName ?? found?.name,
            language: activeLanguage
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return resolved.isEmpty ? placeholder : resolved
    }

    private var isPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        let theme = store.themeSpec.chrome
        let rowBg = theme.text.opacity(0.06)
        let activeChipBg = theme.text.opacity(0.15)
        // Exact `styles/colorSchemes.ts` `textTertiary` (`#48646b` light / `#888888` dark)
        let tertiaryColor = theme.isDark ? Color(bayaanHex: "#888888") : Color(bayaanHex: "#48646b")
        let footerBottomPad = BayaanScale.ms(14)
        // `MushafPlayerOptionsSheet.tsx:737` sets `maxHeight: '85%'` inside RN ActionsSheet while
        // native `UISheetPresentationController` owns the bottom safe area below our custom detent.
        let phoneMaxFraction: CGFloat = 0.85
        let measuredOrEstimated = scrollContentHeight > 0 ? scrollContentHeight : 606

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            dismissAccessibilityIdentifier: "mushaf_audio_options_done",
            onDismiss: { dismiss() },
            maxHeightFraction: isPad ? 0.85 : phoneMaxFraction
        ) {
            VStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Title (`MushafPlayerOptionsSheet.tsx:496,757-762`)
                        Text(t("sheets:mushafPlayer.title", fallbackEn: "Playback Settings", fallbackAr: "إعدادات التشغيل"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                            .padding(.bottom, BayaanScale.ms(20))

                        // Section 1: Select Range
                        VStack(alignment: .leading, spacing: 0) {
                            sectionLabel(
                                t("sheets:mushafPlayer.selectRange", fallbackEn: "Select Range", fallbackAr: "اختر النطاق"),
                                theme: theme
                            )

                            // Starting Verse row
                            dropdownRow(
                                label: t("sheets:mushafPlayer.startingVerse", fallbackEn: "Starting Verse", fallbackAr: "آية البداية"),
                                value: verseLabel(surah: startSurah, ayah: startAyah),
                                expanded: expandedSection == .startVerse,
                                rowBg: rowBg,
                                theme: theme
                            ) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if expandedSection == .startVerse {
                                        expandedSection = nil
                                    } else {
                                        startPickStep = .ayahGrid(startSurah)
                                        expandedSection = .startVerse
                                    }
                                }
                            }

                            if expandedSection == .startVerse {
                                verseAccordionPicker(
                                    step: $startPickStep,
                                    theme: theme
                                ) { pickedSurah, pickedAyah in
                                    startSurah = pickedSurah
                                    startAyah = pickedAyah
                                    if endSurah < startSurah || (endSurah == startSurah && endAyah < startAyah) {
                                        endSurah = startSurah
                                        endAyah = startAyah
                                    }
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        expandedSection = nil
                                    }
                                }
                            }

                            // Ending Verse row
                            dropdownRow(
                                label: t("sheets:mushafPlayer.endingVerse", fallbackEn: "Ending Verse", fallbackAr: "آية النهاية"),
                                value: verseLabel(surah: endSurah, ayah: endAyah),
                                expanded: expandedSection == .endVerse,
                                rowBg: rowBg,
                                theme: theme
                            ) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if expandedSection == .endVerse {
                                        expandedSection = nil
                                    } else {
                                        endPickStep = .ayahGrid(endSurah)
                                        expandedSection = .endVerse
                                    }
                                }
                            }

                            if expandedSection == .endVerse {
                                verseAccordionPicker(
                                    step: $endPickStep,
                                    theme: theme
                                ) { pickedSurah, pickedAyah in
                                    endSurah = pickedSurah
                                    endAyah = pickedAyah
                                    if endSurah < startSurah || (endSurah == startSurah && endAyah < startAyah) {
                                        startSurah = endSurah
                                        startAyah = endAyah
                                    }
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        expandedSection = nil
                                    }
                                }
                            }
                        }
                        .padding(.bottom, BayaanScale.ms(20))

                        // Section 2: Reciter
                        VStack(alignment: .leading, spacing: 0) {
                            sectionLabel(
                                t("sheets:mushafPlayer.reciter", fallbackEn: "Reciter", fallbackAr: "القارئ"),
                                theme: theme
                            )

                            reciterRow(theme: theme, rowBg: rowBg)
                        }
                        .padding(.bottom, BayaanScale.ms(20))

                        // Section 3: Play speed (`MushafPlayerOptionsSheet.tsx:619-640,896-906`)
                        VStack(alignment: .leading, spacing: 0) {
                            sectionLabel(
                                t("sheets:repeat.playSpeed", fallbackEn: "Play speed", fallbackAr: "سرعة التشغيل"),
                                theme: theme
                            )
                            HStack(spacing: BayaanScale.ms(8)) {
                                ForEach(BayaanPlaybackConstants.versePlaybackSpeeds, id: \.self) { rate in
                                    let isActive = abs(store.playbackRate - rate) < 0.05
                                    Button {
                                        store.setPlaybackRate(rate)
                                    } label: {
                                        Text(formatSpeed(rate))
                                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
                                            .foregroundStyle(isActive ? theme.text : tertiaryColor)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, BayaanScale.ms(8))
                                            .background(
                                                isActive ? activeChipBg : rowBg,
                                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(isActive ? .isSelected : [])
                                }
                            }
                        }
                        .padding(.bottom, BayaanScale.ms(20))

                        // Section 4: Play each verse (`MushafPlayerOptionsSheet.tsx:645-666`)
                        VStack(alignment: .leading, spacing: 0) {
                            sectionLabel(
                                t("sheets:repeat.eachVerse", fallbackEn: "Play each verse", fallbackAr: "تكرار كل آية"),
                                theme: theme
                            )
                            HStack(spacing: BayaanScale.ms(8)) {
                                ForEach(repeatOptions, id: \.value) { opt in
                                    let isActive = verseRepeat == opt.value
                                    Button {
                                        verseRepeat = opt.value
                                    } label: {
                                        Text(opt.label)
                                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
                                            .foregroundStyle(isActive ? theme.text : tertiaryColor)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.80)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, BayaanScale.ms(8))
                                            .background(
                                                isActive ? activeChipBg : rowBg,
                                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(isActive ? .isSelected : [])
                                    .accessibilityIdentifier("mushaf_audio_ab_verse_repeat_\(opt.value)")
                                }
                            }
                        }
                        .padding(.bottom, BayaanScale.ms(20))

                        // Section 5: Play the range (`MushafPlayerOptionsSheet.tsx:671-692`)
                        VStack(alignment: .leading, spacing: 0) {
                            sectionLabel(
                                t("sheets:repeat.range", fallbackEn: "Play the range", fallbackAr: "تكرار النطاق"),
                                theme: theme
                            )
                            HStack(spacing: BayaanScale.ms(8)) {
                                ForEach(repeatOptions, id: \.value) { opt in
                                    let isActive = rangeRepeat == opt.value
                                    Button {
                                        rangeRepeat = opt.value
                                    } label: {
                                        Text(opt.label)
                                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
                                            .foregroundStyle(isActive ? theme.text : tertiaryColor)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.80)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, BayaanScale.ms(8))
                                            .background(
                                                isActive ? activeChipBg : rowBg,
                                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(isActive ? .isSelected : [])
                                }
                            }
                        }
                        .padding(.bottom, BayaanScale.ms(20))
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.top, BayaanScale.ms(12))
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: PlaybackOptionsScrollHeightKey.self, value: proxy.size.height)
                        }
                    )
                }
                .frame(maxHeight: measuredOrEstimated)
                .onPreferenceChange(PlaybackOptionsScrollHeightKey.self) { height in
                    if abs(scrollContentHeight - height) > 0.5 {
                        scrollContentHeight = height
                    }
                }

                // Sticky monochrome Play CTA pinned outside scroll (`MushafPlayerOptionsSheet.tsx:697-720,909-938`)
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(theme.text.opacity(0.10))
                        .frame(height: 0.5)
                    Button {
                        let pickedStart = VerseKey(surah: startSurah, ayah: startAyah)
                        let pickedEnd = VerseKey(surah: endSurah, ayah: endAyah)
                        guard canPlay, let range = numbering.hafsRange(from: pickedStart, to: pickedEnd)
                        else { return }
                        let units = numbering.targets(from: pickedStart, to: pickedEnd)
                        applySelectedReciter()
                        saveRepeatCounts()
                        if verseRepeat != 1 || rangeRepeat != 1 {
                            store.configureAbRepeat(
                                startVerse: range.start,
                                endVerse: range.end,
                                verseRepeatCount: verseRepeat,
                                rangeRepeatCount: rangeRepeat,
                                startUnit: units?.first,
                                endUnit: units?.last
                            )
                        } else {
                            // Even at `1x / 1x`, `playMushafSelection` enforces the chosen `end`
                            // boundary cleanly (both same-surah and cross-surah) and clears A-B repeat (`D3-03`).
                            store.playMushafSelection(
                                startVerse: range.start,
                                endVerse: range.end,
                                startUnit: units?.first,
                                endUnit: units?.last
                            )
                        }
                        dismiss()
                    } label: {
                        HStack(spacing: BayaanScale.ms(8)) {
                            BayaanExtendedIconView(
                                .ioniconsPlay,
                                size: BayaanScale.ms(16),
                                color: canPlay ? theme.text : theme.text.opacity(0.25)
                            )
                            Text(t("sheets:mushafPlayer.play", fallbackEn: "Play", fallbackAr: "تشغيل"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: activeLanguage))
                                .foregroundStyle(canPlay ? theme.text : theme.text.opacity(0.25))
                        }
                        .frame(height: BayaanScale.ms(42))
                        .padding(.horizontal, BayaanScale.ms(40))
                        .background(
                            canPlay ? theme.text.opacity(0.10) : theme.text.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    // Avoid `.disabled(!canPlay)` double-dimming our explicit `text@5%` bg / `text@25%` fg (`[M2-PLY-03-R4]`).
                    .allowsHitTesting(canPlay)
                    .accessibilityIdentifier("mushaf_audio_options_play_page")
                    .padding(.top, BayaanScale.ms(12))
                    .padding(.bottom, footerBottomPad)
                }
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        }
        .onAppear {
            store.ensureReciterCatalogLoaded()
            seedRepeatCounts()
            seedInitialRange()
            seedInitialReciter()
        }
        .onChange(of: store.rewayah) { _, rewayah in
            numbering = PlaybackRangeNumbering(rewayah: rewayah, engine: store.engine)
            seedInitialRange()
        }
        // A local sheet: the sheet coordinator shows one sheet at a time and would queue the picker behind this one.
        .unlessExperiment("nested") { view in
            if BayaanExperiment.has("leaf") {
                view.bayaanNestedSheet(isPresented: $showsReciterPicker) {
                    reciterPicker
                }
            } else {
                view.sheet(isPresented: $showsReciterPicker) {
                    reciterPicker
                }
            }
        }
    }

    /// Opens the searchable picker (`handleOpenReciterPicker`, `MushafPlayerOptionsSheet.tsx`).
    private func reciterRow(theme: MushafReadingThemeSpec, rowBg: Color) -> some View {
        Button {
            expandedSection = nil
            showsReciterPicker = true
        } label: {
            HStack(spacing: BayaanScale.ms(8)) {
                Text(selectedReciterLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                BayaanExtendedIconView(
                    .ioniconsChevronDown,
                    size: BayaanScale.ms(16),
                    color: theme.textSecondary
                )
                .rotationEffect(.degrees(isRTL ? 90 : -90))
            }
            .padding(.vertical, BayaanScale.ms(14))
            .padding(.horizontal, BayaanScale.ms(16))
            .background(rowBg, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.bottom, BayaanScale.ms(8))
        .accessibilityIdentifier("mushaf_audio_options_reciter")
    }

    /// One row per recording with verse timings (`MushafReciterPickerSheet.tsx`).
    private var reciterPicker: some View {
        BayaanMushafReciterPickerSheetView(engine: store.engine, selectedRewayatId: selectedRewayatId) { reciter, stream in
            selectedReciterId = reciter.id
            selectedRewayatId = stream.id
            pickedReciterName = reciter.name
        }
    }

    /// The reciter tapped in the list is only a choice until Play (`handlePlayAudio`, `MushafPlayerOptionsSheet.tsx`).
    private func applySelectedReciter() {
        guard let chosen = selectedReciterId, !chosen.isEmpty else { return }
        // Without a pick the seeded recording stays unpinned, so one that lacks a surah can still give way.
        store.selectReciter(chosen, rewayatId: pickedReciterName == nil ? nil : selectedRewayatId)
    }

    /// The sheet opens on the counts last played from it (`savedVerseRepeatCount`,
    /// `MushafPlayerOptionsSheet.tsx`), not on the running playback's, which a verse's one-off Repeat sets to Loop.
    private func seedRepeatCounts() {
        let saved = SavedRepeatCounts { try? store.engine.getPreference(key: $0) }
        verseRepeat = saved.verse
        rangeRepeat = saved.range
    }

    private func saveRepeatCounts() {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        SavedRepeatCounts(verse: verseRepeat, range: rangeRepeat).save { key, value in
            try? store.engine.setPreference(key: key, value: value, updatedAtMs: nowMs)
        }
    }

    private func seedInitialReciter() {
        store.syncPreferredReciter()
        selectedReciterId = store.activeReciterId.isEmpty ? nil : store.activeReciterId
        let rowId = store.selectedReciterOptionId
        selectedRewayatId = store.availableReciters.first { $0.id == rowId }?.rewayahId
    }

    /// What the pickers open on (`pickerDefaults`, `playbackRangePicker.ts`): the range that is set, else
    /// the verses of the page on screen. The verse being recited does not move it.
    nonisolated static func openingRange(
        stored: (start: VerseKey, end: VerseKey)?,
        pageVerses: [VerseKey]
    ) -> (start: VerseKey, end: VerseKey)? {
        if let stored { return stored }
        let verses = pageVerses.filter { $0.ayah > 0 }
        guard let first = verses.first, let last = verses.last else { return nil }
        return (first, last)
    }

    /// The default Ending verse, never before the start a link asked for.
    nonisolated static func endingVerse(_ end: VerseKey, notBefore start: VerseKey) -> VerseKey {
        (end.surah, end.ayah) < (start.surah, start.ayah) ? start : end
    }

    /// The stored ranges and the page hold Hafs verses; the pickers show the mushaf's own numbers.
    private func seedInitialRange() {
        var stored: (start: VerseKey, end: VerseKey)?
        if store.hasActiveAbRepeat || store.isAudioActive,
           let rangeStart = store.repeatRangeStart,
           let rangeEnd = store.repeatRangeEnd {
            stored = (rangeStart, rangeEnd)
        }
        // A reader opened for these options may not have loaded its page yet.
        let layout = store.loadedPages[store.currentPage]
            ?? (try? store.engine.loadPage(script: store.script, rewayah: store.rewayah, pageNumber: store.currentPage))
        let lines = layout?.lines ?? []
        let pageVerses = lines.flatMap { $0.words.map(\.verseKey) }
        if let range = Self.openingRange(stored: stored, pageVerses: pageVerses) {
            setRange(
                fromHafs: range.start,
                to: range.end,
                startUnit: stored == nil ? nil : store.repeatRangeStartUnit,
                endUnit: stored == nil ? nil : store.repeatRangeEndUnit
            )
        } else if let primary = MushafMetadata.primarySurahForPage(store.currentPage, surahs: store.surahs, script: store.script) {
            setRange(
                fromHafs: VerseKey(surah: primary.id, ayah: 1),
                to: VerseKey(surah: primary.id, ayah: primary.versesCount)
            )
        }
        if let pending = store.pendingPlaybackStart {
            store.pendingPlaybackStart = nil
            let start = numbering.verse(of: pending.unit) ?? numbering.firstVerse(holding: pending.verseKey)
            let end = Self.endingVerse(VerseKey(surah: endSurah, ayah: endAyah), notBefore: start)
            startSurah = start.surah
            startAyah = start.ayah
            endSurah = end.surah
            endAyah = end.ayah
        }
    }

    private func setRange(
        fromHafs start: VerseKey,
        to end: VerseKey,
        startUnit: AudioUnitTargetModel? = nil,
        endUnit: AudioUnitTargetModel? = nil
    ) {
        let first = numbering.verse(of: startUnit) ?? numbering.firstVerse(holding: start)
        let last = numbering.verse(of: endUnit) ?? numbering.lastVerse(holding: end)
        startSurah = first.surah
        startAyah = first.ayah
        endSurah = last.surah
        endAyah = last.ayah
    }

    private func verseLabel(surah: UInt16, ayah: UInt16) -> String {
        let label = "\(surahName(for: surah)) \(localizedDigits("\(surah):\(ayah)"))"
        return numbering.isHafsFallback ? "\(label) (\(store.localizedShortRewayahLabel(.hafs)))" : label
    }

    private func dropdownRow(
        label: String,
        value: String,
        expanded: Bool,
        rowBg: Color,
        theme: MushafReadingThemeSpec,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(8)) {
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: activeLanguage))
                    .foregroundStyle(theme.textSecondary)
                Spacer(minLength: 4)
                Text(value)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                BayaanExtendedIconView(
                    .ioniconsChevronDown,
                    size: BayaanScale.ms(16),
                    color: theme.textSecondary
                )
                .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .padding(.vertical, BayaanScale.ms(14))
            .padding(.horizontal, BayaanScale.ms(16))
            .background(rowBg, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.bottom, BayaanScale.ms(8))
    }

    @ViewBuilder
    private func verseAccordionPicker(
        step: Binding<VersePickStep>,
        theme: MushafReadingThemeSpec,
        onSelect: @escaping (UInt16, UInt16) -> Void
    ) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            switch step.wrappedValue {
            case .surahList:
                LazyVStack(spacing: 0) {
                    ForEach(allSurahs, id: \.id) { s in
                        Button {
                            step.wrappedValue = .ayahGrid(s.id)
                        } label: {
                            HStack(spacing: BayaanScale.ms(8)) {
                                Text(localizedDigits("\(s.id)"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: activeLanguage))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(width: BayaanScale.ms(32), alignment: .leading)
                                Text(s.name)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                                    .foregroundStyle(theme.text)
                                Spacer()
                                BayaanExtendedIconView(
                                    isRTL ? .featherChevronLeft : .featherChevronRight,
                                    size: BayaanScale.ms(14),
                                    color: theme.textSecondary
                                )
                            }
                            .padding(.vertical, BayaanScale.ms(12))
                            .padding(.horizontal, BayaanScale.ms(16))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            case .ayahGrid(let surahId):
                let count = numbering.verseCount(of: surahId)
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        step.wrappedValue = .surahList
                    } label: {
                        HStack(spacing: BayaanScale.ms(4)) {
                            BayaanExtendedIconView(
                                isRTL ? .featherChevronRight : .featherChevronLeft,
                                size: BayaanScale.ms(16),
                                color: theme.text
                            )
                            Text(surahName(for: surahId))
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                                .foregroundStyle(theme.text)
                        }
                        .padding(.vertical, BayaanScale.ms(10))
                        .padding(.horizontal, BayaanScale.ms(12))
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: BayaanScale.ms(36)), spacing: BayaanScale.ms(8))],
                        spacing: BayaanScale.ms(8)
                    ) {
                        ForEach(1..<(count + 1), id: \.self) { ayah in
                            Button {
                                onSelect(surahId, UInt16(ayah))
                            } label: {
                                Text(localizedDigits("\(ayah)"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
                                    .foregroundStyle(theme.text)
                                    .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                                    .background(
                                        theme.text.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(12))
                    .padding(.bottom, BayaanScale.ms(12))
                }
            }
        }
        .frame(maxHeight: BayaanScale.ms(240))
        .background(
            theme.text.opacity(0.03),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
        )
        .padding(.bottom, BayaanScale.ms(8))
    }

    private func sectionLabel(_ title: String, theme: MushafReadingThemeSpec) -> some View {
        Text(title)
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
            .foregroundStyle(theme.textSecondary)
            .padding(.bottom, BayaanScale.ms(10))
    }
}
