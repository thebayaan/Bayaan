import BayaanCoreModels
import SwiftUI

extension QuickJumpSheetView {
    // MARK: - Tab 1: Surah (1–114)

    @ViewBuilder
    func surahsBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        surahSortBar(theme: theme)
        surahList(theme: theme)
    }

    private func surahSortBar(theme: MushafReadingThemeSpec) -> some View {
        let totalSurahsCount = store.surahs.isEmpty ? 114 : store.surahs.count
        return HStack(spacing: BayaanScale.ms(8)) {
            ForEach(SurahBrowseSortOption.allCases) { option in
                surahSortButton(option, theme: theme)
            }
            Spacer()
            Text(localizedSurahCount(totalSurahsCount))
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.7))
        }
        .padding(.horizontal, BayaanScale.ms(16))
    }

    private func surahSortButton(_ option: SurahBrowseSortOption, theme: MushafReadingThemeSpec) -> some View {
        let active = sortOption == option
        return Button {
            sortOption = option
            SurahBrowsePreferences.save(option, engine: store.engine)
        } label: {
            Label(localizedSortTitle(option), systemImage: option.systemImage)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: activeLanguage))
                .foregroundStyle(theme.text)
                .padding(.horizontal, BayaanScale.ms(8))
                .padding(.vertical, BayaanScale.ms(6))
                .background(
                    active ? theme.text.opacity(0.10) : theme.sheetCardBackground,
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_sort_\(option.rawValue)")
    }

    private func surahList(theme: MushafReadingThemeSpec) -> some View {
        let surahsById = Dictionary(store.surahs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return List {
            ForEach(surahSections) { section in
                Section {
                    ForEach(section.surahIds, id: \.self) { id in
                        if let surah = surahsById[id] {
                            surahRow(surah, theme: theme)
                        }
                    }
                } header: {
                    if let juz = section.juz {
                        juzHeading(juz, theme: theme)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func juzHeading(_ juz: UInt8, theme: MushafReadingThemeSpec) -> some View {
        let title = juz == 30
            ? t("reader:search.juzAmma", fallbackEn: "Juz 'Amma", fallbackAr: "جزء عمّ")
            : localizedJuzLabel(juz)
        return Text(title)
            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: activeLanguage))
            .textCase(.uppercase)
            .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: activeLanguage))
            .foregroundStyle(theme.textSecondary)
            .padding(EdgeInsets(top: BayaanScale.ms(14), leading: BayaanScale.ms(16), bottom: BayaanScale.ms(6), trailing: BayaanScale.ms(16)))
            .frame(maxWidth: .infinity, alignment: .leading)
            // Pinned over the rows, which must not show through (RN `juzHeader`).
            .background(theme.background)
            .listRowInsets(EdgeInsets())
    }

    private func surahRow(_ surah: SurahMeta, theme: MushafReadingThemeSpec) -> some View {
        let page = MushafMetadata.fromMadaniPage(surah.startPage, script: store.script)
        let versesText = localizedAyahCount(Int(surah.versesCount))
        let pageText = localizedPageLabel(page)
        let revKey = surah.revelationPlace == .makkah ? "common:revelation.Makkah" : "common:revelation.Madinah"
        let revText = t(
            revKey,
            fallbackEn: surah.revelationPlace == .makkah ? "Meccan" : "Medinan",
            fallbackAr: surah.revelationPlace == .makkah ? "مكية" : "مدنية"
        )
        return Button {
            store.jumpToSurah(surah.id)
            dismiss()
        } label: {
            HStack {
                Text(localizedDigits(Int(surah.id)))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: activeLanguage))
                    .foregroundStyle(theme.accent)
                    .frame(width: BayaanScale.ms(28), alignment: .leading)
                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    Text(localizedSurahName(surah))
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.text)
                    Text(
                        isRTL
                            ? "\(revText) · \(versesText) · \(pageText)"
                            : "\(surah.translatedNameEnglish) · \(versesText) · \(pageText)"
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                }
                Spacer()
                if !isRTL {
                    Text(surah.nameArabic)
                        .font(MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(18)))
                        .foregroundStyle(theme.text)
                } else {
                    Text(pageText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .listRowBackground(theme.background)
        .accessibilityIdentifier("quick_jump_surah_\(surah.id)")
    }

    // MARK: - Tab 2: Page (1–604)

    @ViewBuilder
    func pageBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        let milestones: [UInt16] = [1, 2, 50, 100, 150, 200, 250, 300, 350, 400, 450, 500, 550, 582, 604]
        let parsedPage = UInt16(QuickJumpParser.normalizeDigits(pageInput))
        let isValidPage = parsedPage.map { (1...store.totalPages).contains($0) } ?? false
        let rangeStr = "\(localizedDigits(1))–\(localizedDigits(Int(store.totalPages)))"
        let currentPageHint = localizedDigits(Int(store.currentPage))
        let pagePlaceholder = isRTL ? "مثلاً \(currentPageHint)" : "e.g. \(currentPageHint)"

        ScrollView {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                    Text(isRTL ? "الانتقال إلى صفحة (\(rangeStr))" : "GO TO PAGE (1–\(store.totalPages))")
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                        .tracking(headerTracking)
                        .foregroundStyle(theme.sectionLabelColor)
                    HStack(spacing: BayaanScale.ms(10)) {
                        HStack(spacing: BayaanScale.ms(6)) {
                            TextField(pagePlaceholder, text: $pageInput)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: activeLanguage))
                                .foregroundStyle(theme.text)
                                .accessibilityIdentifier("quick_jump_page_input")

                            if !pageInput.isEmpty {
                                Button {
                                    pageInput = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                                .accessibilityIdentifier("quick_jump_page_clear")
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.vertical, BayaanScale.ms(8))
                        .background(theme.background, in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                .stroke(theme.sheetCardBorder, lineWidth: 1)
                        )

                        Button(t("common:keyboard.menus.go", fallbackEn: "Go", fallbackAr: "انتقال")) {
                            if let p = parsedPage, isValidPage {
                                store.jumpToPage(p)
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .disabled(!isValidPage)
                        .accessibilityIdentifier("quick_jump_page_go")
                    }

                    if let p = parsedPage, isValidPage {
                        let surah = MushafMetadata.surahOnPageFallback(p, surahs: store.surahs, script: store.script)
                        let juz = MushafMetadata.juzForPage(p, script: store.script)
                        let rub = isRTL
                            ? MushafMetadata.rubArabicLabel(p, script: store.script)
                            : MushafMetadata.rubMarkerLabel(p, script: store.script)
                        Text("\(localizedPageLabel(p)) · \(localizedSurahName(surah)) · \(localizedJuzLabel(juz)) · \(rub)")
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: activeLanguage))
                            .foregroundStyle(theme.accent)
                    }
                }
                .padding(BayaanScale.ms(16))
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous).stroke(theme.sheetCardBorder, lineWidth: 1))

                Text(isRTL ? "صفحات سريعة" : "QUICK PAGE JUMPS")
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                    .tracking(headerTracking)
                    .foregroundStyle(theme.sectionLabelColor)
                    .padding(.horizontal, BayaanScale.ms(4))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: BayaanScale.ms(68)), spacing: BayaanScale.ms(8))], spacing: BayaanScale.ms(8)) {
                    ForEach(milestones, id: \.self) { p in
                        Button {
                            store.jumpToPage(p)
                            dismiss()
                        } label: {
                            Text(localizedDigits(Int(p)))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                                .foregroundStyle(store.currentPage == p ? theme.background : theme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(10))
                                .background(
                                    store.currentPage == p ? theme.accent : theme.sheetCardBackground,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                        .stroke(theme.sheetCardBorder, lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("quick_jump_milestone_page_\(p)")
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(16))
        }
        .accessibilityIdentifier("quick_jump_page_scroll")
    }

    // MARK: - Tab 3: Juz (1–30)

    @ViewBuilder
    func juzBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        List(1...30, id: \.self) { j in
            let juz = UInt8(j)
            let startPage = MushafMetadata.startPageForJuz(juz, script: store.script)
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            Button {
                store.jumpToJuz(juz)
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(localizedJuzBrowseTitle(j))
                            .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                        Text(
                            isRTL
                                ? (opening?.nameArabic ?? "")
                                : "\(opening?.name ?? "") · \(opening?.nameArabic ?? "")"
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                            .foregroundStyle(theme.textSecondary.opacity(0.75))
                    }
                    Spacer()
                    Text(localizedPageLabel(startPage))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.accent)
                }
            }
            .listRowBackground(theme.background)
            .accessibilityIdentifier("quick_jump_juz_\(j)")
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Tab 4: Hizb (1–60) & Rub' Quarters (1–240)

    @ViewBuilder
    func hizbAndRubBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        List(1...60, id: \.self) { h in
            let hizb = UInt8(h)
            let startPage = MushafMetadata.startPageForHizb(hizb, script: store.script)
            let juz = MushafMetadata.juzForPage(startPage, script: store.script)
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            let isExpanded = expandedHizb == hizb

            VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                HStack {
                    Button {
                        store.jumpToHizb(hizb)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                                Text(
                                    isRTL
                                        ? "الحزب \(localizedDigits(h))"
                                        : "Hizb \(h) · الحزب \(MushafMetadata.toEasternArabicDigits(h))"
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                                    .foregroundStyle(theme.text)
                                Text("\(localizedJuzLabel(juz)) · \(localizedSurahName(opening))")
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                                    .foregroundStyle(theme.textSecondary.opacity(0.75))
                            }
                            Spacer()
                            Text(localizedPageLabel(startPage))
                                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                                .foregroundStyle(theme.accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            expandedHizb = isExpanded ? nil : hizb
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up.circle" : "chevron.down.circle")
                            .font(.system(size: BayaanScale.ms(16)))
                            .foregroundStyle(theme.textSecondary.opacity(0.7))
                            .padding(.leading, BayaanScale.ms(6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        isRTL
                            ? "عرض أرباع الحزب \(localizedDigits(h))"
                            : "Show Rub' quarters for Hizb \(h)"
                    )
                }

                if isExpanded {
                    HStack(spacing: BayaanScale.ms(6)) {
                        ForEach(0..<4, id: \.self) { q in
                            let rubNumber = (h - 1) * 4 + q + 1
                            let rubPage = MushafMetadata.startPageForRub(rubNumber, script: store.script)
                            Button {
                                store.jumpToPage(rubPage)
                                dismiss()
                            } label: {
                                VStack(spacing: BayaanScale.ms(2)) {
                                    Text(localizedQuarterLabel(q))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(theme.text)
                                    Text(isRTL ? "ص \(localizedDigits(Int(rubPage)))" : "p.\(rubPage)")
                                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .regular, language: activeLanguage))
                                        .foregroundStyle(theme.accent)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: BayaanScale.ms(8)))
                                .overlay(RoundedRectangle(cornerRadius: BayaanScale.ms(8)).stroke(theme.sheetCardBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listRowBackground(theme.background)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Tab 5: Ayah (Surah 1–114 : Ayah)

    @ViewBuilder
    func ayahBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        let parsedAyah = UInt16(QuickJumpParser.normalizeDigits(ayahNumberInput))
        let target = ayahTabTarget(parsedAyah)
        let ayahRangeStr = maxAyahForSelectedSurah.map { "\(localizedDigits(1))–\(localizedDigits(Int($0)))" } ?? ""

        ScrollView {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                    Text(isRTL ? "الانتقال إلى سورة وآية" : "GO TO SURAH & AYAH")
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                        .tracking(headerTracking)
                        .foregroundStyle(theme.sectionLabelColor)

                    Picker(
                        t("common:terms.surah", fallbackEn: "Surah", fallbackAr: "سورة"),
                        selection: $selectedAyahSurah
                    ) {
                        ForEach(store.surahs) { surah in
                            Text(
                                isRTL
                                    ? "\(localizedDigits(Int(surah.id))). \(surah.nameArabic)"
                                    : "\(surah.id). \(surah.name) · \(surah.nameArabic)"
                            )
                            .tag(surah.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(theme.accent)

                    HStack(spacing: BayaanScale.ms(10)) {
                        Text(ayahFieldLabel(range: ayahRangeStr))
                            .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                            .foregroundStyle(theme.textSecondary)
                        HStack(spacing: BayaanScale.ms(6)) {
                            TextField(ayahRangeStr, text: $ayahNumberInput)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: activeLanguage))
                                .foregroundStyle(theme.text)
                                .accessibilityIdentifier("quick_jump_ayah_input")

                            if !ayahNumberInput.isEmpty {
                                Button {
                                    ayahNumberInput = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                                .accessibilityIdentifier("quick_jump_ayah_clear")
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.vertical, BayaanScale.ms(8))
                        .background(theme.background, in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                .stroke(theme.sheetCardBorder, lineWidth: 1)
                        )
                        Button(isRTL ? "فتح" : "Open") {
                            if let target {
                                store.openSearchTarget(target)
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .disabled(target == nil)
                        .accessibilityIdentifier("quick_jump_ayah_open")
                    }
                }
                .padding(BayaanScale.ms(16))
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous).stroke(theme.sheetCardBorder, lineWidth: 1))
            }
            .padding(.horizontal, BayaanScale.ms(16))
        }
        .onChange(of: maxAyahForSelectedSurah) { _, lastAyah in
            if let lastAyah,
               let current = UInt16(QuickJumpParser.normalizeDigits(ayahNumberInput)),
               current > lastAyah {
                ayahNumberInput = "1"
            }
        }
    }

    // MARK: - Helpers

    private func ayahTabTarget(_ ayah: UInt16?) -> MushafVerseTarget? {
        guard let ayah else { return nil }
        return MushafSearchVerses.queryTarget(
            surah: selectedAyahSurah,
            ayah: Int(ayah),
            rewayah: store.rewayah,
            units: units(forSurah: selectedAyahSurah)
        )
    }

    private func ayahFieldLabel(range: String) -> String {
        var label = t("common:terms.ayah", fallbackEn: "Ayah", fallbackAr: "آية")
        if !range.isEmpty { label += " (\(range))" }
        guard store.rewayah != .hafs else { return label }
        return "\(label) · \(store.localizedShortRewayahLabel(store.rewayah))"
    }
}
