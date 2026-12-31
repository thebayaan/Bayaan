import BayaanCoreModels
import SwiftUI

// MARK: - Synchronized Full-Player Follow-Along `PlayerQuranView`

/// Follow-along Quran verse list (`QuranView/index.tsx` + `VerseItem.tsx` + `BasmalaHeader.tsx`):
/// - Renders the rewayah's own verses lazily.
/// - Word-level & verse-level active sync via `RtlFlowLayout`.
/// - Long-pressing a word of the word-by-word grid opens Word Study (`initialScreen: .words`).
/// - Unnumbered Fatiha Basmala (`1:0` in Medinan/Basran rewayat: Warsh/Qalun/Al-Duri/Al-Susi) omits
///   verse badge & options button, and opens Word Study with `wordStudyOnly: true`.
public struct PlayerQuranView: View {
    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.playerStudyService) private var studyService
    @Environment(\.bayaanCatalogRevision) var catalogRevision
    @Environment(\.playerTranslationFontSize) var translationFontSize
    @Environment(\.playerVerseTrackingUnavailable) private var isTrackingUnavailable
    @Environment(\.playerStudiedWord) var studiedWord

    public let surahNumber: UInt16
    public let activeAyah: UInt16?
    public let activeVerseKeys: Set<String>
    public let activeUnitKeys: Set<String>
    public let activeWordPosition: UInt16?
    public let isBasmalaActive: Bool
    public let displayedRewayah: RewayahId
    public let followAlongLocked: Bool
    public let showTranslation: Bool
    public let showWordByWord: Bool
    public let arabicFontSize: CGFloat
    public let activeTranslationIds: [String]
    public let tajweedEnabled: Bool
    public let topInset: CGFloat
    public let bottomInset: CGFloat
    public let horizontalPadding: CGFloat?
    public let engine: any BayaanEngineProtocol
    public let onTapVerse: () -> Void
    public let onTapAyahPlay: (UInt16) -> Void
    public let onTapRewayahUnitPlay: ((String, UInt16) -> Void)?
    public let onOpenVerseStudy: ((VerseSelectionPayload) -> Void)?
    public let onUserScrolledManually: (() -> Void)?
    /// Set while the reader has scrolled away from the recitation.
    public let onRecenter: (() -> Void)?

    @State private var loadedRows: PlayerVerseRows.Load = .loading
    @State private var loadAttempt = 0
    @State var marksByRow: [String: PlayerVerseMarks] = [:]
    @State var translationHolders: [VerseKey: [String]] = [:]
    @State var bundledTranslationReady: Bool = PlayerBundledTranslationLookup.shared.isLoaded
    @State var lastVerseLongPressUptimeNs: UInt64 = 0
    @State var lastWordLongPressUptimeNs: UInt64 = 0
    @State var listWidth: CGFloat = 0
    @State private var isAtTop = true
    @State private var surahHeaderHeight: CGFloat = 0
    @State var textStyle = PlayerTextStyle()
    @State private var overlays = PlayerVerseOverlays()
    @State private var settingsRevision = 0

    private struct OverlayRequest: Equatable {
        let rowsKey: String
        let rowCount: Int
        let settingsRevision: Int
        let tajweedEnabled: Bool
        let darkMode: Bool
        let language: LanguageCode
    }

    public init(
        surahNumber: UInt16,
        activeAyah: UInt16?,
        activeVerseKeys: Set<String> = [],
        activeUnitKeys: Set<String> = [],
        activeWordPosition: UInt16? = nil,
        isBasmalaActive: Bool = false,
        displayedRewayah: RewayahId = .hafs,
        followAlongLocked: Bool,
        showTranslation: Bool,
        showWordByWord: Bool = false,
        arabicFontSize: CGFloat = 26,
        activeTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
        tajweedEnabled: Bool = false,
        topInset: CGFloat = 132,
        bottomInset: CGFloat = 276,
        horizontalPadding: CGFloat? = nil,
        engine: any BayaanEngineProtocol,
        onTapVerse: @escaping () -> Void,
        onTapAyahPlay: @escaping (UInt16) -> Void,
        onTapRewayahUnitPlay: ((String, UInt16) -> Void)? = nil,
        onOpenVerseStudy: ((VerseSelectionPayload) -> Void)? = nil,
        onUserScrolledManually: (() -> Void)? = nil,
        onRecenter: (() -> Void)? = nil
    ) {
        self.surahNumber = surahNumber
        self.activeAyah = activeAyah
        self.activeVerseKeys = activeVerseKeys
        self.activeUnitKeys = activeUnitKeys
        self.activeWordPosition = activeWordPosition
        self.isBasmalaActive = isBasmalaActive
        self.displayedRewayah = displayedRewayah
        self.followAlongLocked = followAlongLocked
        self.showTranslation = showTranslation
        self.showWordByWord = showWordByWord
        self.arabicFontSize = arabicFontSize
        self.activeTranslationIds = activeTranslationIds
        self.tajweedEnabled = tajweedEnabled
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.horizontalPadding = horizontalPadding
        self.engine = engine
        self.onTapVerse = onTapVerse
        self.onTapAyahPlay = onTapAyahPlay
        self.onTapRewayahUnitPlay = onTapRewayahUnitPlay
        self.onOpenVerseStudy = onOpenVerseStudy
        self.onUserScrolledManually = onUserScrolledManually
        self.onRecenter = onRecenter
    }

    @MainActor
    var arabicDigitalKhattFont: Font {
        MushafFontLoader.shared.digitalKhattReadingFont(
            for: textStyle.renderer,
            rewayah: displayedRewayah,
            size: BayaanScale.ms(arabicFontSize)
        )
    }

    private var rowsKey: String {
        PlayerVerseRows.key(surah: surahNumber, rewayah: displayedRewayah)
    }

    private var currentRows: [PlayerRewayahVerseModel] {
        guard case let .ready(_, verses, _) = loadedRows.current(for: rowsKey) else { return [] }
        return verses
    }

    var basmalaScrollId: String { "basmala" }

    var basmalaTajweedSpans: [LineTajweedSpanModel] {
        overlays.key == rowsKey ? overlays.basmalaTajweed : []
    }

    /// A verse is being followed. The basmala intro is none (`activeRowKey`, `QuranView/index.tsx`).
    private var isTrackingVerse: Bool {
        activeAyah != nil || !activeUnitKeys.isEmpty
    }

    private func isRewayahVerseActive(_ verse: PlayerRewayahVerseModel) -> Bool {
        if displayedRewayah != .hafs, !activeUnitKeys.isEmpty, let unitKey = verse.unitKey {
            return activeUnitKeys.contains(unitKey)
        }
        if !verse.hafsKeys.isEmpty && !activeVerseKeys.isDisjoint(with: Set(verse.hafsKeys)) {
            return true
        }
        if let activeAyah, verse.verseKey.ayah == activeAyah && verse.verseKey.surah == surahNumber {
            return true
        }
        return false
    }

    private func activeScrollTargetId() -> String? {
        if isBasmalaActive {
            return basmalaScrollId
        }
        return currentRows.first(where: { !$0.isUnnumberedBasmala && isRewayahVerseActive($0) })?.rowKey
    }

    private func scrollToActiveRowOnceLaidOut(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            // The list has to lay out the new rows before it can scroll to one.
            try? await Task.sleep(for: .milliseconds(50))
            guard let target = activeScrollTargetId() else { return }
            proxy.scrollTo(target, anchor: .center)
        }
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    verseRows
                }
                .padding(.horizontal, horizontalPadding ?? BayaanScale.ms(20))
                .padding(.top, listTopPadding)
                .padding(.bottom, bottomInset)
                .onGeometryChange(for: Bool.self) { geo in
                    geo.frame(in: .scrollView).minY > -1
                } action: { atTop in
                    isAtTop = atTop
                }
            }
            // A new surah starts at its top, not at the offset of the one before.
            .id(rowsKey)
            .modifier(
                PlayerPullDownToClose(isAtTop: isAtTop) {
                    // Nothing to unlock from until a verse is being followed (`index.tsx:723`).
                    guard isTrackingVerse else { return }
                    onUserScrolledManually?()
                }
            )
            .task {
                if !bundledTranslationReady {
                    await PlayerBundledTranslationLookup.shared.preloadAsync()
                    bundledTranslationReady = true
                }
            }
            .task(id: "\(rowsKey)|\(loadAttempt)") {
                let eng = engine
                let study = studyService
                let rw = displayedRewayah
                let surah = surahNumber
                let loaded = await Task.detached(priority: .userInitiated) {
                    PlayerVerseRows.load(engine: eng, studyService: study, surah: surah, rewayah: rw)
                }.value
                guard !Task.isCancelled else { return }
                loadedRows = loaded
                translationHolders = PlayerVerseRows.translationHolders(of: currentRows)
                reloadMarks()
            }
            .task(id: overlayRequest) {
                await loadOverlays()
            }
            .onChange(of: sheetCoordinator?.activeSheet == nil) { _, isNil in
                if isNil {
                    reloadMarks()
                    settingsRevision &+= 1
                }
            }
            // The player opens, and the queue closes, in the middle of a surah.
            .onChange(of: currentRows.isEmpty) { _, isEmpty in
                guard !isEmpty, followAlongLocked else { return }
                scrollToActiveRowOnceLaidOut(proxy)
            }
            .onChange(of: activeAyah) { _, _ in
                guard followAlongLocked, let target = activeScrollTargetId() else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .onChange(of: activeUnitKeys) { _, _ in
                guard followAlongLocked, let target = activeScrollTargetId() else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .onChange(of: isBasmalaActive) { _, active in
                guard followAlongLocked, active else { return }
                withAnimation(.easeInOut(duration: 0.30)) {
                    proxy.scrollTo(basmalaScrollId, anchor: .center)
                }
            }
            .onChange(of: followAlongLocked) { _, locked in
                guard locked, let target = activeScrollTargetId() else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .accessibilityIdentifier("player_quran_scroll")
            .overlay(alignment: .bottomTrailing) {
                if let onRecenter, isTrackingVerse {
                    recenterButton(onRecenter)
                }
            }
        }
    }

    /// Back to the verse being recited, without leaving immersive mode.
    private func recenterButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BayaanIconView(.locate, size: 20, color: theme.text)
                .frame(width: BayaanScale.ms(40), height: BayaanScale.ms(40))
                .background(theme.card, in: Circle())
                .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .padding(.trailing, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.vs(16))
        .accessibilityLabel(
            BayaanPlayerStudyL10n.t(
                "player:a11y.followAlong",
                engine: engine,
                language: language,
                en: "Follow along",
                ar: "المتابعة مع التلاوة"
            )
        )
        .accessibilityIdentifier("player_recenter_button")
    }

    @ViewBuilder
    private var verseRows: some View {
        switch loadedRows.current(for: rowsKey) {
        case .loading:
            loadingView
        case .failed:
            failedView
        case let .ready(_, verses, basmala):
            surahDivider
                .onGeometryChange(for: CGSize.self) { geo in
                    geo.size
                } action: { size in
                    surahHeaderHeight = size.height
                    listWidth = size.width
                }
            if !basmala.isEmpty {
                basmalaHeader(basmala)
            }
            if isTrackingUnavailable {
                trackingUnavailableLine
            }
            ForEach(verses) { verse in
                if verse.isUnnumberedBasmala {
                    unnumberedFatihaBasmalaRow(verse)
                        .id(basmalaScrollId)
                } else {
                    rewayahVerseRow(verse: verse, isActive: followAlongLocked && isRewayahVerseActive(verse))
                        .id(verse.rowKey)
                }
            }
        }
    }

    /// The surah header lies within the top inset, behind the floating header, so what follows it
    /// starts at the inset (`effectivePaddingTop`, `QuranView/index.tsx`).
    private var listTopPadding: CGFloat {
        guard case .ready = loadedRows.current(for: rowsKey) else { return topInset }
        return max(0, topInset - surahHeaderHeight)
    }

    private var surahDivider: some View {
        let meta = try? engine.surah(number: surahNumber)
        let name = (language == .ar ? meta?.nameArabic : meta?.name) ?? ""
        let number = BayaanPlayerStudyL10n.tWith(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(surahNumber)")],
            engine: engine,
            language: language,
            en: "Surah {{number}}",
            ar: "سورة {{number}}"
        )
        return PlayerSurahDividerView(
            surahNumber: surahNumber,
            name: name,
            spokenName: name.isEmpty ? number : "\(number), \(name)",
            frameColor: theme.textSecondary,
            nameColor: theme.text
        )
    }

    private var overlayRequest: OverlayRequest {
        OverlayRequest(
            rowsKey: rowsKey,
            rowCount: currentRows.count,
            settingsRevision: settingsRevision,
            tajweedEnabled: tajweedEnabled,
            darkMode: theme.isDarkMode,
            language: language
        )
    }

    private func loadOverlays() async {
        let style = PlayerTextStyle.load(engine: engine, rewayah: displayedRewayah, tajweedEnabled: tajweedEnabled)
        textStyle = style
        let rows = currentRows
        guard let study = studyService, !rows.isEmpty else { return }
        let eng = engine
        let rewayah = displayedRewayah
        let surah = surahNumber
        let darkMode = theme.isDarkMode
        let loaded = await Task.detached(priority: .userInitiated) {
            PlayerVerseRows.overlays(
                engine: eng,
                studyService: study,
                rows: rows,
                surah: surah,
                rewayah: rewayah,
                style: style,
                darkMode: darkMode
            )
        }.value
        guard !Task.isCancelled else { return }
        overlays = loaded
    }

    private var wordDecorations: [UInt32: PlayerWordDecoration] {
        overlays.key == rowsKey ? overlays.words : [:]
    }

    /// Arabic in the reader's colours and weight. `differences` are scalar ranges of `text`.
    private func arabicText(
        _ text: String,
        spans: PlayerWordDecoration,
        differences: [Range<Int>]
    ) -> PlayerArabicText {
        let divineNameColor = textStyle.allahNames?.color(isDark: theme.isDarkMode)
        let plain = TajweedSpanRenderer.attributedString(
            text: text,
            tajweedSpans: spans.tajweed,
            allahNameSpans: spans.allahNames,
            defaultColor: theme.text,
            isDarkMode: theme.isDarkMode,
            highlightDivineNames: divineNameColor != nil,
            divineNameColor: divineNameColor ?? theme.text
        )
        var tinted = plain
        let scalars = text.unicodeScalars
        for range in differences where range.upperBound <= scalars.count {
            let start = scalars.index(scalars.startIndex, offsetBy: range.lowerBound)
            let end = scalars.index(scalars.startIndex, offsetBy: range.upperBound)
            if let from = AttributedString.Index(start, within: tinted),
               let to = AttributedString.Index(end, within: tinted) {
                tinted[from..<to].backgroundColor = Color(argb: 0x4DFF_6B35)
            }
        }
        return PlayerArabicText(
            text: tinted,
            glyphs: plain,
            strokeWidth: textStyle.strokeWidth(fontSize: BayaanScale.ms(arabicFontSize))
        )
    }

    func wordText(_ word: WbwWord) -> PlayerArabicText {
        let decoration = wordDecorations[word.id] ?? PlayerWordDecoration()
        let length = word.textUthmani.unicodeScalars.count
        return arabicText(
            word.textUthmani,
            spans: decoration,
            differences: decoration.isDifferent ? [0..<length] : []
        )
    }

    func verseText(_ verse: PlayerRewayahVerseModel, medallion: String?) -> PlayerArabicText {
        let decoration = PlayerVerseRows.verseDecoration(
            text: verse.arabicText,
            words: verse.words,
            decorations: wordDecorations
        )
        return arabicText(
            medallion.map { "\(verse.arabicText) \($0)" } ?? verse.arabicText,
            spans: decoration.spans,
            differences: decoration.differences
        )
    }

    @ViewBuilder
    func transliterationLine(_ verse: PlayerRewayahVerseModel) -> some View {
        if let size = textStyle.transliterationSize,
           overlays.key == rowsKey,
           let text = overlays.transliterations[verse.rowKey] {
            Text(text)
                .font(BayaanFont.ui(size: BayaanScale.ms(size), weight: .regular))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, BayaanScale.vs(8))
        }
    }

    private func reloadMarks() {
        let rows = currentRows
        guard !rows.isEmpty, let annotations = try? engine.annotationsForSurah(surahNumber) else {
            marksByRow = [:]
            return
        }
        marksByRow = PlayerVerseRows.marks(for: rows, annotations: annotations, rewayah: displayedRewayah)
    }

    private func verseUnitsText(_ key: String, en: String, ar: String) -> String {
        let label = BayaanPlayerStudyL10n.shortRewayah(displayedRewayah, engine: engine, language: language)
        return BayaanPlayerStudyL10n.tWith(
            key,
            params: [TranslationParam(key: "rewayah", value: label)],
            engine: engine,
            language: language,
            en: en,
            ar: ar
        )
    }

    private var loadingView: some View {
        ProgressView()
            .tint(theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: BayaanScale.vs(240))
            .contentShape(Rectangle())
            .onTapGesture(perform: onTapVerse)
            .accessibilityLabel(
                verseUnitsText(
                    "reader:verseUnits.loading",
                    en: "Loading the {{rewayah}} verses",
                    ar: "جارٍ تحميل آيات رواية {{rewayah}}"
                )
            )
            .accessibilityIdentifier("player_verses_loading")
    }

    private var failedView: some View {
        VStack(spacing: BayaanScale.ms(12)) {
            Text(
                verseUnitsText(
                    "reader:verseUnits.loadFailed",
                    en: "Couldn't load the {{rewayah}} verses.",
                    ar: "تعذّر تحميل آيات رواية {{rewayah}}."
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .multilineTextAlignment(.center)

            Button {
                loadedRows = .loading
                loadAttempt += 1
            } label: {
                Text(
                    BayaanPlayerStudyL10n.t(
                        "common:actions.tryAgain",
                        engine: engine,
                        language: language,
                        en: "Try again",
                        ar: "حاول مجددًا"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.vertical, BayaanScale.ms(9))
                .background(theme.text.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                verseUnitsText(
                    "reader:verseUnits.retryLabel",
                    en: "Try loading the {{rewayah}} verses again",
                    ar: "أعد محاولة تحميل آيات رواية {{rewayah}}"
                )
            )
            .accessibilityIdentifier("player_verses_retry")
        }
        .frame(maxWidth: .infinity, minHeight: BayaanScale.vs(240))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTapVerse)
    }

    private var trackingUnavailableLine: some View {
        Text(BayaanPlayerStudyL10n.t(
            "reader:playback.trackingUnavailable",
            engine: engine,
            language: language,
            en: "Verse tracking unavailable",
            ar: "تتبّع الآيات غير متاح"
        ))
        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
        .foregroundStyle(theme.textSecondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, BayaanScale.ms(8))
        .accessibilityIdentifier("player_tracking_unavailable")
    }
}

/// SwiftUI text has no stroke: a second copy, offset by the stroke's width, thickens the glyphs.
struct PlayerArabicText: View {
    let text: AttributedString
    /// The same text without backgrounds, so a tint is not painted twice.
    let glyphs: AttributedString
    let strokeWidth: CGFloat

    var body: some View {
        if strokeWidth > 0 {
            Text(text)
                .offset(x: -strokeWidth / 2)
                .overlay {
                    Text(glyphs)
                        .offset(x: strokeWidth / 2)
                        .accessibilityHidden(true)
                }
        } else {
            Text(text)
        }
    }
}
