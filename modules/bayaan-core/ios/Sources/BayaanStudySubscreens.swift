import SwiftUI
import UIKit

// MARK: - 1:1 Native SwiftUI Translation Screen (Literal Match to TranslationContent.tsx)

@available(iOS 16.0, *)
struct BayaanTranslationView: View {
    let initialSurah: Int
    let initialAyah: Int
    let rangeVerseKeys: [String]
    let theme: BayaanNativeSheetTheme

    @State private var currentSurah: Int
    @State private var currentAyah: Int
    @State private var selectedEditionId: String
    @State private var editions: [BayaanTranslationEdition] = []
    @State private var arabicText: String = ""
    @State private var textsByEdition: [String: String] = [:]

    init(
        surah: Int,
        ayah: Int,
        rangeVerseKeys: [String],
        theme: BayaanNativeSheetTheme
    ) {
        self.initialSurah = surah
        self.initialAyah = ayah
        self.rangeVerseKeys = rangeVerseKeys
        self.theme = theme
        _currentSurah = State(initialValue: surah)
        _currentAyah = State(initialValue: ayah)
        _selectedEditionId = State(initialValue: theme.selectedTranslationId)
    }

    private var currentVerseKey: String { "\(currentSurah):\(currentAyah)" }
    private var maxAyah: Int { BayaanStudyDatabaseHost.shared.surahAyahCount(currentSurah) }
    private var isFirst: Bool { currentSurah == 1 && currentAyah == 1 }
    private var isLast: Bool { currentSurah == 114 && currentAyah >= maxAyah }

    private var activeEdition: BayaanTranslationEdition? {
        editions.first(where: { $0.identifier == selectedEditionId }) ?? editions.first
    }

    private var otherEditions: [BayaanTranslationEdition] {
        editions.filter { $0.identifier != activeEdition?.identifier }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Centered verse badge (`styles.verseBadge`)
                    HStack {
                        Spacer()
                        Text(currentVerseKey)
                            .font(theme.manropeSemiBold(11.5))
                            .tracking(0.3)
                            .foregroundStyle(theme.textSecondary.opacity(0.7))
                            .padding(.horizontal, bayaanMS(12))
                            .padding(.vertical, bayaanMS(4))
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                    .fill(theme.textColor.opacity(0.05))
                            )
                        Spacer()
                    }
                    .padding(.bottom, 14)

                    // Arabic text preview (directly on sheet, matching SkiaVersePreview)
                    if !arabicText.isEmpty {
                        Text(arabicText)
                            .font(theme.quranWord(max(22, min(28, theme.arabicFontSize))))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.trailing)
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .environment(\.layoutDirection, .rightToLeft)
                    }

                    // Divider (`styles.divider`)
                    Rectangle()
                        .fill(theme.subtleBorder)
                        .frame(height: 1)
                        .padding(.vertical, 12)

                    // Active Translation
                    if let active = activeEdition {
                        Text(active.name.uppercased())
                            .font(theme.manropeSemiBold(10.5))
                            .tracking(1.2)
                            .foregroundStyle(theme.textTertiary)
                            .padding(.bottom, 6)

                        let bodyText = textsByEdition[active.identifier] ?? ""
                        if !bodyText.isEmpty {
                            Text(bodyText)
                                .font(active.isRTL ? theme.scheherazade(16) : theme.manropeRegular(15))
                                .foregroundStyle(theme.textSecondary)
                                .multilineTextAlignment(active.isRTL ? .trailing : .leading)
                                .lineSpacing(6)
                                .frame(maxWidth: .infinity, alignment: active.isRTL ? .trailing : .leading)
                        } else {
                            Text("Translation not available")
                                .font(theme.manropeRegular(14))
                                .foregroundStyle(theme.textTertiary)
                        }
                    }

                    // Other translations with monochrome "Switch" pill (`styles.otherTranslationHeader`)
                    ForEach(otherEditions) { ed in
                        Rectangle()
                            .fill(theme.subtleBorder)
                            .frame(height: 1)
                            .padding(.vertical, 12)

                        Button {
                            selectedEditionId = ed.identifier
                        } label: {
                            HStack(alignment: .center) {
                                Text(ed.name.uppercased())
                                    .font(theme.manropeSemiBold(10.5))
                                    .tracking(1.2)
                                    .foregroundStyle(theme.textTertiary)
                                Spacer()
                                Text("Switch")
                                    .font(theme.manropeSemiBold(11))
                                    .tracking(0.3)
                                    .foregroundStyle(theme.textColor.opacity(0.6))
                                    .padding(.horizontal, bayaanMS(10))
                                    .padding(.vertical, bayaanMS(4))
                                    .background(
                                        RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                            .fill(theme.subtleBorder)
                                    )
                            }
                            .padding(.bottom, 6)
                        }
                        .buttonStyle(.plain)

                        let bodyText = textsByEdition[ed.identifier] ?? ""
                        if !bodyText.isEmpty {
                            Text(bodyText)
                                .font(ed.isRTL ? theme.scheherazade(15) : theme.manropeRegular(14))
                                .foregroundStyle(theme.textSecondary.opacity(0.7))
                                .multilineTextAlignment(ed.isRTL ? .trailing : .leading)
                                .lineSpacing(5)
                                .frame(maxWidth: .infinity, alignment: ed.isRTL ? .trailing : .leading)
                        } else {
                            Text("Translation not available")
                                .font(theme.manropeRegular(14))
                                .foregroundStyle(theme.textTertiary)
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }

            // Exact RN Prev / Next footer (`styles.footer` in TranslationContent.tsx)
            bayaanSheetStepperFooter(
                isFirst: isFirst,
                isLast: isLast,
                label: currentVerseKey,
                theme: theme,
                onPrev: goPrevious,
                onNext: goNext
            )
        }
        .onAppear { loadEditionsAndContent() }
    }

    private func goPrevious() {
        if currentAyah > 1 {
            currentAyah -= 1
        } else if currentSurah > 1 {
            currentSurah -= 1
            currentAyah = BayaanStudyDatabaseHost.shared.surahAyahCount(currentSurah)
        }
        loadContent()
    }

    private func goNext() {
        if currentAyah < maxAyah {
            currentAyah += 1
        } else if currentSurah < 114 {
            currentSurah += 1
            currentAyah = 1
        }
        loadContent()
    }

    private func loadEditionsAndContent() {
        DispatchQueue.global(qos: .userInitiated).async {
            let eds = BayaanStudyDatabaseHost.shared.availableTranslations()
            DispatchQueue.main.async {
                self.editions = eds
                self.loadContent()
            }
        }
    }

    private func loadContent() {
        let vk = currentVerseKey
        let rew = theme.rewayah
        let eds = editions
        DispatchQueue.global(qos: .userInitiated).async {
            let host = BayaanStudyDatabaseHost.shared
            let ar = host.getVerseArabicText(verseKey: vk, rewayah: rew)
            var map: [String: String] = [:]
            for ed in eds {
                map[ed.identifier] = host.getTranslation(verseKey: vk, editionId: ed.identifier).text
            }
            DispatchQueue.main.async {
                self.arabicText = ar
                self.textsByEdition = map
            }
        }
    }
}

// MARK: - 1:1 Native SwiftUI Tafseer Screen (Literal Match to TafseerContent.tsx)

@available(iOS 16.0, *)
struct BayaanTafseerView: View {
    let initialSurah: Int
    let initialAyah: Int
    let theme: BayaanNativeSheetTheme
    let onOpenSettings: () -> Void

    @State private var currentSurah: Int
    @State private var currentAyah: Int
    @State private var editions: [BayaanTafseerEdition] = []
    @State private var selectedEditionId: String? = nil
    @State private var showSelector: Bool = false
    @State private var arabicText: String = ""
    @State private var entry: BayaanTafseerEntry? = nil
    @State private var blocks: [BayaanStudyDatabaseHost.HtmlBlock] = []
    @State private var isLoading: Bool = true

    init(
        surah: Int,
        ayah: Int,
        theme: BayaanNativeSheetTheme,
        onOpenSettings: @escaping () -> Void
    ) {
        self.initialSurah = surah
        self.initialAyah = ayah
        self.theme = theme
        self.onOpenSettings = onOpenSettings
        _currentSurah = State(initialValue: surah)
        _currentAyah = State(initialValue: ayah)
    }

    private var currentVerseKey: String { "\(currentSurah):\(currentAyah)" }
    private var maxAyah: Int { BayaanStudyDatabaseHost.shared.surahAyahCount(currentSurah) }
    private var isFirst: Bool { currentSurah == 1 && currentAyah == 1 }
    private var isLast: Bool { currentSurah == 114 && currentAyah >= maxAyah }

    private var activeEdition: BayaanTafseerEdition? {
        editions.first(where: { $0.identifier == selectedEditionId }) ?? editions.first
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Centered verse badge
                    HStack {
                        Spacer()
                        Text(currentVerseKey)
                            .font(theme.manropeSemiBold(11.5))
                            .tracking(0.3)
                            .foregroundStyle(theme.textSecondary.opacity(0.7))
                            .padding(.horizontal, bayaanMS(12))
                            .padding(.vertical, bayaanMS(4))
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                    .fill(theme.textColor.opacity(0.05))
                            )
                        Spacer()
                    }
                    .padding(.bottom, 14)

                    // Arabic text directly on sheet
                    if !arabicText.isEmpty {
                        Text(arabicText)
                            .font(theme.quranWord(max(22, min(28, theme.arabicFontSize))))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.trailing)
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .environment(\.layoutDirection, .rightToLeft)
                    }

                    Rectangle()
                        .fill(theme.subtleBorder)
                        .frame(height: 1)
                        .padding(.vertical, 12)

                    if editions.isEmpty && !isLoading {
                        // Exact RN empty state (`styles.emptyState`)
                        Button(action: onOpenSettings) {
                            VStack(spacing: bayaanMS(8)) {
                                BayaanIcons.StackedVolumes(size: bayaanMS(32), color: theme.textColor.opacity(0.2))
                                Text("No Tafaseer Downloaded")
                                    .font(theme.manropeSemiBold(15))
                                    .foregroundStyle(theme.textColor.opacity(0.7))
                                    .padding(.top, 4)
                                Text("Tap here to download a tafseer and view commentary.")
                                    .font(theme.manropeRegular(12.5))
                                    .foregroundStyle(theme.textTertiary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, bayaanMS(16))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        }
                        .buttonStyle(.plain)
                    } else {
                        // Selector button when >1 tafaseer downloaded
                        if editions.count > 1 {
                            Button {
                                showSelector.toggle()
                            } label: {
                                HStack {
                                    Text(activeEdition?.name ?? "Select Tafseer")
                                        .font(theme.manropeSemiBold(13))
                                        .foregroundStyle(theme.textColor.opacity(0.85))
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: showSelector ? "chevron.up" : "chevron.down")
                                        .font(.system(size: bayaanMS(13)))
                                        .foregroundStyle(theme.textColor.opacity(0.5))
                                }
                                .padding(.horizontal, bayaanMS(14))
                                .padding(.vertical, bayaanMS(10))
                                .background(
                                    RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                        .fill(theme.subtle)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, 12)

                            if showSelector {
                                VStack(spacing: 0) {
                                    ForEach(editions) { ed in
                                        let isActive = ed.identifier == activeEdition?.identifier
                                        Button {
                                            selectedEditionId = ed.identifier
                                            showSelector = false
                                            loadTafseer()
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(ed.name)
                                                        .font(isActive ? theme.manropeSemiBold(13) : theme.manropeMedium(13))
                                                        .foregroundStyle(isActive ? theme.textColor : theme.textColor.opacity(0.85))
                                                        .lineLimit(1)
                                                    if !ed.language.isEmpty {
                                                        Text(ed.language.capitalized)
                                                            .font(theme.manropeRegular(11))
                                                            .foregroundStyle(theme.textTertiary)
                                                    }
                                                }
                                                Spacer()
                                                if isActive {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: bayaanMS(13), weight: .semibold))
                                                        .foregroundStyle(theme.textColor)
                                                }
                                            }
                                            .padding(.vertical, bayaanMS(10))
                                            .padding(.horizontal, bayaanMS(14))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                        .fill(theme.subtle)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                        )
                                )
                                .padding(.bottom, 12)
                            }
                        } else if let active = activeEdition {
                            Text(active.name.uppercased())
                                .font(theme.manropeSemiBold(10.5))
                                .tracking(1.2)
                                .foregroundStyle(theme.textTertiary)
                                .padding(.bottom, 6)
                        }

                        if isLoading {
                            HStack {
                                Spacer()
                                ProgressView().tint(theme.textColor)
                                Spacer()
                            }
                            .padding(.vertical, 20)
                        } else if blocks.isEmpty {
                            Text("Tafseer not available for this verse")
                                .font(theme.manropeRegular(14))
                                .foregroundStyle(theme.textTertiary)
                        } else {
                            if let e = entry, let fa = e.fromAyah, let ta = e.toAyah, ta > fa {
                                Text("VERSES \(currentSurah):\(fa)–\(ta)")
                                    .font(theme.manropeSemiBold(10.5))
                                    .tracking(1.2)
                                    .foregroundStyle(theme.textTertiary)
                                    .padding(.bottom, 8)
                            }
                            VStack(alignment: (entry?.isRTL ?? false) ? .trailing : .leading, spacing: 12) {
                                ForEach(blocks) { block in
                                    let rtl = block.isArabic || (entry?.isRTL ?? false)
                                    Text(block.text)
                                        .font(
                                            block.isHeading
                                                ? (rtl ? theme.scheherazade(18, bold: true) : theme.manropeSemiBold(15.5))
                                                : (rtl ? theme.scheherazade(17) : theme.manropeRegular(15))
                                        )
                                        .foregroundStyle(block.isHeading ? theme.textColor : theme.textSecondary)
                                        .multilineTextAlignment(rtl ? .trailing : .leading)
                                        .lineSpacing(rtl ? 7 : 6)
                                        .frame(maxWidth: .infinity, alignment: rtl ? .trailing : .leading)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }

            bayaanSheetStepperFooter(
                isFirst: isFirst,
                isLast: isLast,
                label: currentVerseKey,
                theme: theme,
                onPrev: goPrevious,
                onNext: goNext
            )
        }
        .onAppear { loadInitial() }
    }

    private func goPrevious() {
        if currentAyah > 1 {
            currentAyah -= 1
        } else if currentSurah > 1 {
            currentSurah -= 1
            currentAyah = BayaanStudyDatabaseHost.shared.surahAyahCount(currentSurah)
        }
        loadTafseer()
    }

    private func goNext() {
        if currentAyah < maxAyah {
            currentAyah += 1
        } else if currentSurah < 114 {
            currentSurah += 1
            currentAyah = 1
        }
        loadTafseer()
    }

    private func loadInitial() {
        DispatchQueue.global(qos: .userInitiated).async {
            let eds = BayaanStudyDatabaseHost.shared.availableTafaseer()
            DispatchQueue.main.async {
                self.editions = eds
                self.selectedEditionId = eds.first?.identifier
                self.loadTafseer()
            }
        }
    }

    private func loadTafseer() {
        let vk = currentVerseKey
        let edId = selectedEditionId
        let rew = theme.rewayah
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let host = BayaanStudyDatabaseHost.shared
            let ar = host.getVerseArabicText(verseKey: vk, rewayah: rew)
            let tf = host.getTafseer(verseKey: vk, editionId: edId)
            let parsed = tf.map { BayaanStudyDatabaseHost.parseTafseerHtmlBlocks($0.html) } ?? []
            DispatchQueue.main.async {
                self.arabicText = ar
                self.entry = tf
                self.blocks = parsed
                self.isLoading = false
            }
        }
    }
}

// MARK: - 1:1 Native SwiftUI Theme Screen (Literal Match to ThemeContent.tsx)

@available(iOS 16.0, *)
struct BayaanThemeView: View {
    let surah: Int
    let ayah: Int
    let theme: BayaanNativeSheetTheme

    @State private var themeInfo: BayaanThemeInfo? = nil
    @State private var loaded: Bool = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if let info = themeInfo {
                    Text(info.theme)
                        .font(theme.manropeSemiBold(17))
                        .foregroundStyle(theme.textColor)
                        .padding(.bottom, 16)

                    // Single bordered info card (`styles.card` in ThemeContent.tsx)
                    VStack(spacing: 0) {
                        infoRow(
                            label: "Surah",
                            value: BayaanStudyDatabaseHost.shared.surahNameEnglish(info.surah)
                        )
                        infoDivider
                        infoRow(
                            label: "Passage",
                            value: "\(info.surah):\(info.ayahFrom) – \(info.surah):\(info.ayahTo)"
                        )
                        infoDivider
                        infoRow(
                            label: "Verses",
                            value: "\(max(1, info.ayahTo - info.ayahFrom + 1))"
                        )
                    }
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .fill(theme.subtle)
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                    .strokeBorder(theme.subtleBorder, lineWidth: 1)
                            )
                    )
                } else if loaded {
                    Text("No thematic data for this verse.")
                        .font(theme.manropeRegular(14))
                        .foregroundStyle(theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                let res = BayaanStudyDatabaseHost.shared.getThemes(surah: surah, ayah: ayah).first
                DispatchQueue.main.async {
                    self.themeInfo = res
                    self.loaded = true
                }
            }
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(theme.manropeMedium(13.5))
                .foregroundStyle(theme.textTertiary)
            Spacer()
            Text(value)
                .font(theme.manropeSemiBold(13.5))
                .foregroundStyle(theme.textColor.opacity(0.85))
        }
        .padding(.vertical, bayaanMS(12))
        .padding(.horizontal, bayaanMS(14))
    }

    private var infoDivider: some View {
        Rectangle()
            .fill(theme.subtleBorder)
            .frame(height: 0.5)
            .padding(.horizontal, bayaanMS(14))
    }
}

// MARK: - 1:1 Native SwiftUI Word by Word Screen (Literal Match to WBWContent.tsx)

@available(iOS 16.0, *)
struct BayaanWBWView: View {
    let surah: Int
    let ayah: Int
    let theme: BayaanNativeSheetTheme
    let onOpenWordStudy: (String, Int) -> Void

    @StateObject private var audioPlayer = BayaanWordAudioPlayer.shared
    @State private var words: [BayaanStudyWordItem] = []
    @State private var selectedPosition: Int? = nil

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                BayaanRTLFlowLayout(horizontalSpacing: bayaanMS(8), verticalSpacing: bayaanMS(10)) {
                    ForEach(words) { word in
                        let isSelected = selectedPosition == word.position
                        VStack(spacing: 3) {
                            Text(word.displayText)
                                .font(theme.quranWord(max(22, min(28, theme.arabicFontSize))))
                                .foregroundStyle(theme.textColor)
                            if let wbw = word.wbw {
                                if theme.wbwShowTransliteration && !wbw.transliteration.isEmpty {
                                    Text(wbw.transliteration)
                                        .font(theme.manropeRegular(10.5))
                                        .italic()
                                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                                        .lineLimit(1)
                                }
                                if theme.wbwShowTranslation && !wbw.translation.isEmpty {
                                    Text(wbw.translation)
                                        .font(theme.manropeMedium(11.5))
                                        .foregroundStyle(theme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                            }
                        }
                        .padding(.horizontal, bayaanMS(8))
                        .padding(.vertical, bayaanMS(6))
                        .background(
                            RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                .fill(isSelected ? theme.textColor.opacity(0.09) : Color.clear)
                        )
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selectedPosition = (selectedPosition == word.position) ? nil : word.position
                            audioPlayer.togglePlay(verseKey: word.verseKey, position: word.position)
                        }
                        .onLongPressGesture {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            onOpenWordStudy(word.verseKey, word.position)
                        }
                    }
                }
                .padding(.horizontal, bayaanMS(10))
                .padding(.vertical, bayaanMS(8))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )
            }
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .onAppear {
            let vk = "\(surah):\(ayah)"
            DispatchQueue.global(qos: .userInitiated).async {
                let list = BayaanStudyDatabaseHost.shared.buildStudyWords(verseKeys: [vk])
                DispatchQueue.main.async {
                    self.words = list
                }
            }
        }
        .onDisappear { audioPlayer.stop() }
    }
}

// MARK: - 1:1 Native SwiftUI Similar Verses & Shared Phrases (Literal Match to SimilarVersesContent.tsx)

@available(iOS 16.0, *)
struct BayaanSimilarVersesView: View {
    let verseKey: String
    let mode: String // "similar" | "phrases"
    let theme: BayaanNativeSheetTheme
    let onOpenVerse: (String, Int) -> Void

    @State private var similar: [BayaanSimilarVerse] = []
    @State private var phrases: [BayaanSharedPhraseGroup] = []
    @State private var expandedMatchKeys: Set<String> = []
    @State private var expandedPhraseIds: Set<Int> = []
    @State private var showAllSimilar: Bool = false
    @State private var isLoading: Bool = true

    var body: some View {
        Group {
            if isLoading {
                VStack {
                    ProgressView()
                        .tint(theme.textSecondary)
                        .padding(.vertical, 40)
                    Spacer()
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        if mode == "phrases" && !phrases.isEmpty {
                            Text("SHARED PHRASES")
                                .font(theme.manropeSemiBold(10))
                                .tracking(1.2)
                                .foregroundStyle(theme.textTertiary)
                                .padding(.leading, 2)
                                .padding(.bottom, 6)

                            ForEach(phrases) { grp in
                                let otherMatches = grp.matches.filter { $0.verseKey != verseKey }
                                if !otherMatches.isEmpty {
                                    let isExpandedList = expandedPhraseIds.contains(grp.id)
                                    let shownMatches = isExpandedList ? otherMatches : Array(otherMatches.prefix(10))

                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(grp.phraseText)
                                            .font(theme.quranWord(bayaanMS(18)))
                                            .foregroundStyle(theme.textColor)
                                            .multilineTextAlignment(.trailing)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .environment(\.layoutDirection, .rightToLeft)
                                            .padding(.bottom, bayaanMS(8))

                                        Text("Found in \(grp.ayahCount) \(grp.ayahCount == 1 ? "verse" : "verses")")
                                            .font(theme.manropeMedium(11))
                                            .foregroundStyle(theme.textTertiary)
                                            .padding(.bottom, bayaanMS(6))

                                        ForEach(shownMatches) { m in
                                            let s = Int(m.verseKey.split(separator: ":").first ?? "1") ?? 1
                                            let sName = BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
                                            let rowExpanded = expandedMatchKeys.contains(m.verseKey)

                                            VStack(alignment: .leading, spacing: 0) {
                                                Button {
                                                    if rowExpanded { expandedMatchKeys.remove(m.verseKey) }
                                                    else { expandedMatchKeys.insert(m.verseKey) }
                                                } label: {
                                                    HStack(spacing: bayaanMS(6)) {
                                                        Image(systemName: rowExpanded ? "chevron.up" : "chevron.down")
                                                            .font(.system(size: bayaanMS(12)))
                                                            .foregroundStyle(theme.textSecondary)
                                                        Text(m.verseKey)
                                                            .font(theme.manropeSemiBold(13))
                                                            .foregroundStyle(theme.textColor)
                                                            .frame(minWidth: bayaanMS(50), alignment: .leading)
                                                        Text(sName)
                                                            .font(theme.manropeRegular(12))
                                                            .foregroundStyle(theme.textSecondary.opacity(0.7))
                                                        Spacer()
                                                    }
                                                    .padding(.vertical, bayaanMS(8))
                                                    .padding(.horizontal, bayaanMS(4))
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)

                                                if rowExpanded {
                                                    VStack(alignment: .trailing, spacing: bayaanMS(8)) {
                                                        Rectangle().fill(theme.textColor.opacity(0.05)).frame(height: 1)
                                                        Text(m.arabicText)
                                                            .font(theme.quranWord(bayaanMS(18)))
                                                            .foregroundStyle(theme.textColor)
                                                            .multilineTextAlignment(.trailing)
                                                            .lineSpacing(6)
                                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                                            .environment(\.layoutDirection, .rightToLeft)
                                                        Button {
                                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                            onOpenVerse(m.verseKey, m.pageNumber)
                                                        } label: {
                                                            HStack(spacing: bayaanMS(4)) {
                                                                Text("Go to verse")
                                                                    .font(theme.manropeSemiBold(12))
                                                                    .foregroundStyle(theme.textColor)
                                                                Image(systemName: "arrow.right")
                                                                    .font(.system(size: bayaanMS(12), weight: .semibold))
                                                                    .foregroundStyle(theme.textColor)
                                                            }
                                                            .padding(.vertical, bayaanMS(4))
                                                            .padding(.horizontal, bayaanMS(8))
                                                        }
                                                        .buttonStyle(.plain)
                                                    }
                                                    .padding(.horizontal, bayaanMS(8))
                                                    .padding(.bottom, bayaanMS(10))
                                                }
                                            }
                                        }

                                        if otherMatches.count > 10 {
                                            Button {
                                                if isExpandedList { expandedPhraseIds.remove(grp.id) }
                                                else { expandedPhraseIds.insert(grp.id) }
                                            } label: {
                                                Text(isExpandedList ? "Show less" : "+\(otherMatches.count - 10) more")
                                                    .font(theme.manropeMedium(12))
                                                    .foregroundStyle(theme.textTertiary)
                                                    .frame(maxWidth: .infinity, alignment: .center)
                                                    .padding(.top, 4)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(bayaanMS(14))
                                    .background(
                                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                            .fill(theme.subtle)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                                    .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                            )
                                    )
                                    .padding(.bottom, bayaanMS(10))
                                }
                            }
                        } else if mode == "similar" && !similar.isEmpty {
                            Text("SIMILAR WORDING")
                                .font(theme.manropeSemiBold(10))
                                .tracking(1.2)
                                .foregroundStyle(theme.textTertiary)
                                .padding(.leading, 2)
                                .padding(.bottom, 6)

                            let list = showAllSimilar ? similar : Array(similar.prefix(20))
                            ForEach(list) { item in
                                let s = Int(item.matchedVerseKey.split(separator: ":").first ?? "1") ?? 1
                                let sName = BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    onOpenVerse(item.matchedVerseKey, item.pageNumber)
                                } label: {
                                    VStack(alignment: .leading, spacing: bayaanMS(6)) {
                                        Text("\(item.matchedVerseKey) · \(sName)")
                                            .font(theme.manropeSemiBold(13))
                                            .foregroundStyle(theme.textColor)
                                        Text(item.arabicText)
                                            .font(theme.quranWord(bayaanMS(16)))
                                            .foregroundStyle(theme.textSecondary)
                                            .multilineTextAlignment(.trailing)
                                            .lineSpacing(5)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .environment(\.layoutDirection, .rightToLeft)
                                    }
                                    .padding(bayaanMS(14))
                                    .background(
                                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                            .fill(theme.subtle)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                                    .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                                .padding(.bottom, bayaanMS(8))
                            }

                            if similar.count > 20 {
                                Button {
                                    showAllSimilar.toggle()
                                } label: {
                                    Text(showAllSimilar ? "Show less" : "+\(similar.count - 20) more")
                                        .font(theme.manropeMedium(12))
                                        .foregroundStyle(theme.textTertiary)
                                        .frame(maxWidth: .infinity, alignment: .center)
                                        .padding(.top, 4)
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Text("No similar verses found for this ayah.")
                                .font(theme.manropeRegular(14))
                                .foregroundStyle(theme.textTertiary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.top, 30)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .onAppear {
            let vk = verseKey
            let m = mode
            let rew = theme.rewayah
            DispatchQueue.global(qos: .userInitiated).async {
                let host = BayaanStudyDatabaseHost.shared
                if m == "similar" {
                    let res = host.getSimilarVerses(verseKey: vk, rewayah: rew)
                    DispatchQueue.main.async {
                        self.similar = res
                        self.isLoading = false
                    }
                } else {
                    let res = host.getSharedPhrases(verseKey: vk, rewayah: rew)
                    DispatchQueue.main.async {
                        self.phrases = res
                        self.isLoading = false
                    }
                }
            }
        }
    }
}

// MARK: - 1:1 Native SwiftUI Highlight Picker (Literal Match to HighlightContent.tsx)

@available(iOS 16.0, *)
struct BayaanHighlightPickerView: View {
    let arabicPreview: String
    let currentColor: String?
    let theme: BayaanNativeSheetTheme
    let onPickColor: (String?) -> Void

    private let palette: [(id: String, swatch: Color)] = [
        ("yellow", Color(red: 255/255, green: 243/255, blue: 176/255).opacity(0.30)),
        ("green", Color(red: 184/255, green: 240/255, blue: 192/255).opacity(0.30)),
        ("blue", Color(red: 176/255, green: 212/255, blue: 255/255).opacity(0.30)),
        ("orange", Color(red: 255/255, green: 212/255, blue: 176/255).opacity(0.30)),
        ("purple", Color(red: 212/255, green: 176/255, blue: 255/255).opacity(0.30)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Arabic Verse Preview Card (`styles.previewCard`)
            if !arabicPreview.isEmpty {
                Text(arabicPreview)
                    .font(theme.quranWord(bayaanMS(20)))
                    .foregroundStyle(theme.textColor)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .environment(\.layoutDirection, .rightToLeft)
                    .padding(bayaanMS(14))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(theme.textColor.opacity(0.03))
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .strokeBorder(theme.textColor.opacity(0.05), lineWidth: 1)
                            )
                    )
                    .padding(.bottom, bayaanMS(14))
            }

            Text("CHOOSE COLOR")
                .font(theme.manropeSemiBold(10))
                .tracking(1.2)
                .foregroundStyle(theme.textTertiary)
                .padding(.leading, 2)
                .padding(.bottom, 4)

            HStack(spacing: bayaanMS(14)) {
                Spacer(minLength: 0)
                ForEach(palette, id: \.id) { item in
                    let isActive = currentColor == item.id
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onPickColor(item.id)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(item.swatch)
                                .frame(width: bayaanMS(44), height: bayaanMS(44))
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            isActive ? theme.textColor.opacity(0.4) : theme.hairline,
                                            lineWidth: isActive ? 2.5 : 1.5
                                        )
                                )
                            if isActive {
                                Image(systemName: "checkmark")
                                    .font(.system(size: bayaanMS(18), weight: .semibold))
                                    .foregroundStyle(Color(white: 0.2))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(bayaanMS(16))
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                    .fill(theme.subtle)
                    .overlay(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .strokeBorder(theme.subtleBorder, lineWidth: 1)
                    )
            )
            .padding(.bottom, bayaanMS(14))

            if currentColor != nil {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onPickColor(nil)
                } label: {
                    HStack(spacing: bayaanMS(8)) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: bayaanMS(15)))
                        Text("Remove Highlight")
                            .font(theme.manropeSemiBold(15))
                    }
                    .foregroundStyle(Color(red: 1.0, green: 0.27, blue: 0.27))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(Color(red: 1.0, green: 0.27, blue: 0.27).opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)
        }
    }
}

// MARK: - 1:1 Native SwiftUI Note Editor (Literal Match to NoteContent.tsx)

@available(iOS 16.0, *)
struct BayaanNoteEditorView: View {
    let arabicPreview: String
    let isRange: Bool
    let initialText: String
    let theme: BayaanNativeSheetTheme
    let onSave: (String) -> Void

    @State private var noteText: String

    init(
        arabicPreview: String,
        isRange: Bool,
        initialText: String,
        theme: BayaanNativeSheetTheme,
        onSave: @escaping (String) -> Void
    ) {
        self.arabicPreview = arabicPreview
        self.isRange = isRange
        self.initialText = initialText
        self.theme = theme
        self.onSave = onSave
        _noteText = State(initialValue: initialText)
    }

    private var canSave: Bool {
        !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if !arabicPreview.isEmpty {
                    Text(arabicPreview)
                        .font(theme.quranWord(bayaanMS(20)))
                        .foregroundStyle(theme.textColor)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(isRange ? 3 : 2)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .environment(\.layoutDirection, .rightToLeft)
                        .padding(bayaanMS(14))
                        .background(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .fill(theme.textColor.opacity(0.03))
                                .overlay(
                                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                        .strokeBorder(theme.textColor.opacity(0.05), lineWidth: 1)
                                )
                        )
                        .padding(.bottom, bayaanMS(14))
                }

                ZStack(alignment: .topLeading) {
                    if noteText.isEmpty {
                        Text("Write your note here...")
                            .font(theme.manropeRegular(15))
                            .foregroundStyle(theme.textSecondary.opacity(0.5))
                            .padding(.horizontal, bayaanMS(14))
                            .padding(.vertical, bayaanMS(14))
                    }
                    TextEditor(text: $noteText)
                        .font(theme.manropeRegular(15))
                        .foregroundStyle(theme.textColor)
                        .scrollContentBackground(.hidden)
                        .padding(bayaanMS(8))
                }
                .frame(minHeight: 120, maxHeight: 220)
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )
                .padding(.bottom, bayaanMS(16))

                // Monochrome Save Button (`styles.saveButton` in NoteContent.tsx)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onSave(noteText.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    HStack(spacing: bayaanMS(8)) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: bayaanMS(15)))
                        Text("Save Note")
                            .font(theme.manropeSemiBold(15))
                    }
                    .foregroundStyle(theme.textColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(theme.subtlePill)
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .strokeBorder(theme.textColor.opacity(0.10), lineWidth: 1)
                            )
                    )
                    .opacity(canSave ? 1.0 : 0.35)
                }
                .disabled(!canSave)
                .buttonStyle(.plain)
            }
            .padding(.bottom, 24)
        }
    }
}

// MARK: - 1:1 Native SwiftUI Share Screen (Literal Match to ShareContent.tsx)

@available(iOS 16.0, *)
struct BayaanShareVerseView: View {
    let surahName: String
    let verseRefLabel: String
    let arabicText: String
    let translationText: String
    let theme: BayaanNativeSheetTheme
    let onDone: () -> Void

    @State private var showBasmallah = false
    @State private var showWatermark = true

    private var shareMessage: String {
        var parts: [String] = []
        if showBasmallah { parts.append("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ") }
        if !arabicText.isEmpty { parts.append(arabicText) }
        if !translationText.isEmpty { parts.append(translationText) }
        parts.append("-- Quran \(surahName) \(verseRefLabel)")
        return parts.joined(separator: "\n\n")
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Share Card Preview
                VStack(alignment: .trailing, spacing: 10) {
                    if showBasmallah {
                        Text("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ")
                            .font(theme.quranWord(bayaanMS(18)))
                            .foregroundStyle(theme.textColor.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    Text(arabicText)
                        .font(theme.quranWord(bayaanMS(21)))
                        .foregroundStyle(theme.textColor)
                        .multilineTextAlignment(.trailing)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .environment(\.layoutDirection, .rightToLeft)

                    if !translationText.isEmpty {
                        Text(translationText)
                            .font(theme.manropeRegular(13.5))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    HStack {
                        Text("Quran \(surahName) \(verseRefLabel)")
                            .font(theme.manropeSemiBold(11.5))
                            .foregroundStyle(theme.textTertiary)
                        Spacer()
                        if showWatermark {
                            Text("Bayaan")
                                .font(theme.manropeSemiBold(11))
                                .foregroundStyle(theme.textTertiary.opacity(0.7))
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(bayaanMS(16))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )
                .padding(.bottom, 8)

                // Exact toggle rows (`styles.toggleRow`)
                Toggle(isOn: $showBasmallah) {
                    Text("Show Basmallah")
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(theme.textColor)
                }
                .padding(.vertical, 6)

                Toggle(isOn: $showWatermark) {
                    Text("Show Watermark")
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(theme.textColor)
                }
                .padding(.vertical, 6)
                .padding(.bottom, 12)

                // Exact monochrome Share Buttons (`styles.primaryButton` & `styles.secondaryButton`)
                VStack(spacing: bayaanMS(10)) {
                    ShareLink(item: shareMessage) {
                        HStack(spacing: bayaanMS(8)) {
                            Image(systemName: "textformat")
                                .font(.system(size: bayaanMS(15)))
                            Text("Share as Text")
                                .font(theme.manropeSemiBold(15))
                        }
                        .foregroundStyle(theme.textColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .fill(theme.subtlePill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                        .strokeBorder(theme.textColor.opacity(0.10), lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIPasteboard.general.string = shareMessage
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onDone()
                    } label: {
                        HStack(spacing: bayaanMS(8)) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: bayaanMS(15)))
                            Text("Copy")
                                .font(theme.manropeSemiBold(15))
                        }
                        .foregroundStyle(theme.textColor.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .fill(theme.subtle)
                                .overlay(
                                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                        .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 24)
        }
    }
}

// MARK: - Exact RN SheetFooter Prev / Next Bar (TranslationContent & TafseerContent)

@available(iOS 16.0, *)
@ViewBuilder
private func bayaanSheetStepperFooter(
    isFirst: Bool,
    isLast: Bool,
    label: String,
    theme: BayaanNativeSheetTheme,
    onPrev: @escaping () -> Void,
    onNext: @escaping () -> Void
) -> some View {
    VStack(spacing: 0) {
        Rectangle()
            .fill(theme.subtleBorder)
            .frame(height: 1)
        HStack(spacing: bayaanMS(8)) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onPrev()
            } label: {
                HStack(spacing: bayaanMS(4)) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: bayaanMS(15), weight: .medium))
                    Text("Prev")
                        .font(theme.manropeSemiBold(14))
                }
                .foregroundStyle(isFirst ? theme.textColor.opacity(0.3) : theme.textColor)
                .padding(.horizontal, bayaanMS(14))
                .frame(minWidth: 44, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )
                .opacity(isFirst ? 0.4 : 1.0)
            }
            .disabled(isFirst)
            .buttonStyle(.plain)

            Spacer()

            Text(label)
                .font(theme.manropeSemiBold(12.5))
                .tracking(0.3)
                .foregroundStyle(theme.textTertiary)

            Spacer()

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onNext()
            } label: {
                HStack(spacing: bayaanMS(4)) {
                    Text("Next")
                        .font(theme.manropeSemiBold(14))
                    Image(systemName: "chevron.right")
                        .font(.system(size: bayaanMS(15), weight: .medium))
                }
                .foregroundStyle(isLast ? theme.textColor.opacity(0.3) : theme.textColor)
                .padding(.horizontal, bayaanMS(14))
                .frame(minWidth: 44, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )
                .opacity(isLast ? 0.4 : 1.0)
            }
            .disabled(isLast)
            .buttonStyle(.plain)
        }
        .padding(.top, 12)
        .padding(.bottom, 18)
    }
}
