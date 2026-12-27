import BayaanCoreModels
import Foundation
import SwiftUI

/// Live follow-along recitation modal view strictly aligned to `origin/develop`:
/// - Uses the single `recitationHideText` boolean toggle (no invented 4-mode masking picker).
/// - Renders RTL word progress with transparent `rgba(0,0,0,0)` instant-reveal hidden text,
///   monochrome active word highlight, unified `#D32F2F`/`#FF6B6B` mistake ink + round-cap dotted
///   underlines, static `#FF3B30` mic tint (no pulse), and all `origin/develop` recitation sheets.
public struct HifzRecitationView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.bayaanLanguage) private var language
    @State private var viewActions = BayaanViewActions()

    @Bindable public var controller: IosRecitationController
    public var engine: (any BayaanEngineProtocol)?
    public var arabicFontName: String?
    public var onBack: (() -> Void)?
    public var onMistakeWordTap: ((HifzWordState) -> Void)?

    @State private var practiceTarget: PracticeTargetModel? = nil

    public init(
        controller: IosRecitationController,
        engine: (any BayaanEngineProtocol)? = nil,
        arabicFontName: String? = nil,
        onBack: (() -> Void)? = nil,
        onMistakeWordTap: ((HifzWordState) -> Void)? = nil
    ) {
        self.controller = controller
        self.engine = engine
        self.arabicFontName = arabicFontName
        self.onBack = onBack
        self.onMistakeWordTap = onMistakeWordTap
    }

    private func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        let palette = HifzStudioPalette.studio(isDark: colorScheme == .dark)
        let ui = controller.uiState
        let modelState = controller.modelManager.state

        ZStack {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar(ui: ui, modelState: modelState, palette: palette)

                if let banner = ui.activeBanner {
                    HifzMistakeToastView(
                        banner: banner,
                        palette: palette,
                        engine: engine ?? controller.appEngine,
                        onDismiss: { controller.dismissBanner() }
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let err = ui.errorMessage {
                    Text(err)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(palette.red.foreground)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.red.tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }

                ScrollView {
                    HifzPassageWordFlowView(
                        words: ui.words,
                        palette: palette,
                        arabicFontName: arabicFontName,
                        onWordTap: { word in
                            onMistakeWordTap?(word)
                        }
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
                }

                HifzControlBarView(
                    phase: ui.phase,
                    hideText: ui.hideText,
                    isSpeechActive: ui.isSpeechActive,
                    palette: palette,
                    engine: engine ?? controller.appEngine,
                    onStartRecitation: { controller.startRecitation() },
                    onStopRecitation: { controller.stopRecitation() },
                    onPeekNextWord: { controller.peekNextWord() },
                    onPeekNextAyah: { controller.peekNextAyah() },
                    onToggleHideText: { controller.setHideText(!ui.hideText) }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ui.activeBanner?.id)
        .sheet(isPresented: Binding(
            get: { controller.uiState.showSummarySheet },
            set: { if !$0 { controller.dismissSummarySheet() } }
        )) {
            RecitationSummarySheetView(
                controller: controller,
                engine: engine ?? controller.appEngine,
                onShowVerse: { _ in controller.dismissSummarySheet() },
                onRetryTarget: { target in
                    practiceTarget = target
                }
            )
        }
        .sheet(isPresented: Binding(
            get: { controller.uiState.showModelDownloadSheet },
            set: { if !$0 { controller.dismissModelDownloadSheet() } }
        )) {
            RecitationIntroSheetView(
                controller: controller,
                onConfirmDownloadAndStart: {
                    controller.startModelDownload(includeJudge: true, autoStartAfter: true)
                },
                onNotNow: {
                    controller.dismissModelDownloadSheet()
                },
                engine: engine ?? controller.appEngine
            )
        }
        .sheet(item: $practiceTarget) { target in
            RecitationPracticeSheetView(
                controller: controller,
                target: target,
                engine: engine ?? controller.appEngine
            )
        }
    }

    private func headerBar(
        ui: HifzUiState,
        modelState: ModelManagerState,
        palette: HifzStudioPalette
    ) -> some View {
        let eng = engine ?? controller.appEngine
        return HStack(spacing: 8) {
            Button {
                controller.stopRecitation()
                if let onBack {
                    onBack()
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: BayaanScale.ms(18), weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(RecitationL10n.tr("common:actions.back", engine: eng, language: language, en: "Back", ar: "رجوع"))

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    ui.passageTitle.isEmpty
                        ? RecitationL10n.tr("sheets:recitationIntro.title", engine: eng, language: language, en: "Follow my recitation", ar: "تابع تلاوتي")
                        : ui.passageTitle
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                if ui.summary.totalWords > 0 {
                    let attempted = RecitationL10n.formatNumber(ui.summary.attempted, engine: eng, language: language)
                    let total = RecitationL10n.formatNumber(ui.summary.totalWords, engine: eng, language: language)
                    Text(language == .ar ? "\(attempted)/\(total) كلمة" : "\(attempted)/\(total) words")
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                controller.openSummaryAndHistorySheet()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: BayaanScale.ms(17), weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                RecitationL10n.tr(
                    "settings:mushafSettings.recitation.historyLabel",
                    engine: eng,
                    language: language,
                    en: "Recitation history",
                    ar: "سجل التلاوة"
                )
            )

            Button {
                controller.openModelDownloadSheet()
            } label: {
                BayaanSheetVectorIcon(
                    modelState.isV1BundleReady ? .featherInfo : .featherDownload,
                    size: BayaanScale.ms(18),
                    color: palette.textPrimary
                )
                .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                RecitationL10n.tr(
                    "settings:mushafSettings.recitation.modelLabel",
                    engine: eng,
                    language: language,
                    en: "Recognition model",
                    ar: "نموذج التعرّف"
                )
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

// MARK: - 24-Bar Animated Mic Waveform Pill

public struct HifzMicWaveformPillView: View {
    @Environment(\.bayaanLanguage) private var language

    public let phase: HifzRecitationPhase
    public let isSpeechActive: Bool
    public let waveformBars: [Float]
    public let statusText: String
    public let palette: HifzStudioPalette

    public var body: some View {
        let dotColor: Color = switch phase {
        case .error: palette.red.foreground
        case .listening where isSpeechActive: palette.liveMicRed
        case .listening: palette.textPrimary
        default: palette.textMuted
        }
        let barColor = isSpeechActive ? palette.liveMicRed : palette.textPrimary.opacity(0.55)

        HStack(spacing: 10) {
            if phase == .loadingEngine || phase == .downloading {
                ProgressView()
                    .controlSize(.small)
                    .tint(palette.textPrimary)
            } else {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
            }

            if phase == .listening {
                HStack(alignment: .center, spacing: 2) {
                    ForEach(Array(waveformBars.enumerated()), id: \.offset) { _, level in
                        let clamped = CGFloat(min(max(level, 0.05), 1.0))
                        Capsule()
                            .fill(barColor)
                            .frame(width: 2.2, height: max(3, 22 * clamped))
                    }
                }
                .frame(height: 22)
                .animation(.easeOut(duration: 0.08), value: waveformBars)
                .accessibilityLabel(language == .ar ? "موجة التلاوة المباشرة" : "Live recitation waveform")
            }

            Text(statusText.isEmpty ? (language == .ar ? "جاهز" : "Ready") : statusText)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.surfaceElevated, in: Capsule())
        .overlay(Capsule().stroke(palette.border, lineWidth: 0.5))
        .shadow(color: Color.black.opacity(0.08), radius: 6, y: 2)
    }
}

// MARK: - RTL Progressive Passage Word Flow

public struct HifzPassageWordFlowView: View {
    public let words: [HifzWordState]
    public let palette: HifzStudioPalette
    public let arabicFontName: String?
    public let onWordTap: (HifzWordState) -> Void

    public var body: some View {
        HifzRtlFlowLayout(horizontalSpacing: 8, verticalSpacing: 12) {
            ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                HifzWordChipView(
                    word: word,
                    palette: palette,
                    arabicFontName: arabicFontName,
                    onTap: { onWordTap(word) }
                )

                let isLastOfAyah = idx == words.count - 1
                    || words[idx + 1].ayah != word.ayah
                    || words[idx + 1].surah != word.surah
                if isLastOfAyah {
                    HifzAyahEndBadgeView(ayahNumber: Int(word.ayah), palette: palette)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct HifzWordChipView: View {
    let word: HifzWordState
    let palette: HifzStudioPalette
    let arabicFontName: String?
    let onTap: () -> Void

    private let wordFontSize: CGFloat = 26

    var body: some View {
        // Unified `mistakeColor = #D32F2F (light) / #FF6B6B (dark)` for BOTH `.mistake` and `.skipped`
        // (`useRecitationMarkColors.ts:14-16`), with round-cap dotted underline (`SkiaLine.tsx:495,526-558`).
        let isMarkedMistake = word.status == .mistake || word.status == .skipped
        let isHidden = word.visibility == .hidden && !isMarkedMistake
        let isCurrent = word.status == .current && !isHidden
        let mistakeColor = palette.red.mushafInk

        // Strictly transparent `rgba(0,0,0,0)` on hidden words — ZERO placeholder boxes/bars!
        // Monochrome active word highlight `Color(text).alpha(0.25 light / 0.22 dark)` (`useRecitationLineHighlights.ts:85-99`).
        // NO colored background boxes on `.mistake` or `.skipped` words.
        let bg: Color = if isCurrent {
            palette.textPrimary.opacity(palette.isDark ? 0.22 : 0.25)
        } else {
            .clear
        }

        let fg: Color = if isMarkedMistake {
            mistakeColor
        } else if isHidden {
            .clear
        } else {
            palette.textPrimary
        }

        let dotWidth = max(1.5, wordFontSize * 0.07)

        Button(action: onTap) {
            Text(word.arabicText)
                .font(arabicFont(size: wordFontSize))
                .tracking(0)
                .foregroundStyle(fg)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .frame(minWidth: 28)
                .background(bg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(alignment: .bottom) {
                    if isMarkedMistake {
                        HifzDottedUnderlineShape()
                            .stroke(
                                mistakeColor,
                                style: StrokeStyle(
                                    lineWidth: dotWidth,
                                    lineCap: .round,
                                    dash: [0.01, dotWidth * 2.2]
                                )
                            )
                            .frame(height: dotWidth)
                            .padding(.horizontal, 4)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func arabicFont(size: CGFloat) -> Font {
        if let arabicFontName, !arabicFontName.isEmpty {
            return .custom(arabicFontName, size: size)
        }
        return MushafFontLoader.shared.arabicReadingFont(size: size)
    }
}

private struct HifzDottedUnderlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y = rect.midY
        path.move(to: CGPoint(x: rect.minX, y: y))
        path.addLine(to: CGPoint(x: rect.maxX, y: y))
        return path
    }
}

private struct HifzAyahEndBadgeView: View {
    @Environment(\.bayaanLanguage) private var language
    let ayahNumber: Int
    let palette: HifzStudioPalette

    var body: some View {
        Text(Self.arabicIndicDigits(ayahNumber))
            .font(BayaanFont.ui(size: 12, weight: .medium, language: language))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 28, height: 28)
            .overlay(Circle().stroke(palette.textMuted.opacity(0.45), lineWidth: 1))
    }

    private static func arabicIndicDigits(_ value: Int) -> String {
        let map: [Character: Character] = [
            "0": "٠", "1": "١", "2": "٢", "3": "٣", "4": "٤",
            "5": "٥", "6": "٦", "7": "٧", "8": "٨", "9": "٩",
        ]
        return String(String(value).map { map[$0] ?? $0 })
    }
}

private struct HifzRtlFlowLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 360
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        let totalHeight = rows.reduce(CGFloat(0)) { acc, row in
            acc + row.height
        } + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        return CGSize(width: maxW, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var rightX = bounds.maxX
            for item in row.items {
                let x = rightX - item.size.width
                let itemY = y + (row.height - item.size.height) * 0.5
                item.subview.place(
                    at: CGPoint(x: x, y: itemY),
                    proposal: ProposedViewSize(item.size)
                )
                rightX = x - horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct RowItem {
        let subview: LayoutSubview
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem]
        var width: CGFloat
        var height: CGFloat
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row(items: [], width: 0, height: 0)

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if !current.items.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row(items: [RowItem(subview: subview, size: size)], width: size.width, height: size.height)
            } else {
                current.items.append(RowItem(subview: subview, size: size))
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - Mistake Toast Banner

public struct HifzMistakeToastView: View {
    @Environment(\.bayaanLanguage) private var language
    public let banner: HifzMistakeBanner
    public let palette: HifzStudioPalette
    public let engine: (any BayaanEngineProtocol)?
    public let onDismiss: () -> Void

    public init(
        banner: HifzMistakeBanner,
        palette: HifzStudioPalette,
        engine: (any BayaanEngineProtocol)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.banner = banner
        self.palette = palette
        self.engine = engine
        self.onDismiss = onDismiss
    }

    public var body: some View {
        // Unified mistake color `#D32F2F` light / `#FF6B6B` dark (`useRecitationMarkColors.ts:14-16`)
        let heat = palette.red
        let label = RecitationL10n.markKindMessage(
            kind: banner.kind.toMarkKind,
            status: .mistake,
            engine: engine,
            language: language
        )
        let refText = RecitationL10n.localizeDigits("\(banner.surah):\(banner.ayah)", language: language)

        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: BayaanScale.ms(18), weight: .medium))
                .foregroundStyle(heat.foreground)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(label) · \(refText)")
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(heat.foreground)
                    .multilineTextAlignment(.leading)
                if banner.kind != .added && !banner.arabicText.isEmpty {
                    Text(banner.arabicText)
                        .font(MushafFontLoader.shared.arabicReadingFont(size: 17))
                        .tracking(0)
                        .foregroundStyle(palette.textPrimary)
                        .environment(\.layoutDirection, .rightToLeft)
                }
            }

            Spacer()

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language == .ar ? "إغلاق التنبيه" : "Dismiss alert")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
    }
}

// MARK: - Bottom Control Bar (`RecitationMicButton.tsx:222-261` 1:1)

public struct HifzControlBarView: View {
    @Environment(\.bayaanLanguage) private var language
    public let phase: HifzRecitationPhase
    public let hideText: Bool
    public let isSpeechActive: Bool
    public let palette: HifzStudioPalette
    public let engine: (any BayaanEngineProtocol)?
    public let onStartRecitation: () -> Void
    public let onStopRecitation: () -> Void
    public let onPeekNextWord: () -> Void
    public let onPeekNextAyah: () -> Void
    public let onToggleHideText: () -> Void

    public init(
        phase: HifzRecitationPhase,
        hideText: Bool,
        isSpeechActive: Bool,
        palette: HifzStudioPalette,
        engine: (any BayaanEngineProtocol)? = nil,
        onStartRecitation: @escaping () -> Void,
        onStopRecitation: @escaping () -> Void,
        onPeekNextWord: @escaping () -> Void,
        onPeekNextAyah: @escaping () -> Void,
        onToggleHideText: @escaping () -> Void
    ) {
        self.phase = phase
        self.hideText = hideText
        self.isSpeechActive = isSpeechActive
        self.palette = palette
        self.engine = engine
        self.onStartRecitation = onStartRecitation
        self.onStopRecitation = onStopRecitation
        self.onPeekNextWord = onPeekNextWord
        self.onPeekNextAyah = onPeekNextAyah
        self.onToggleHideText = onToggleHideText
    }

    public var body: some View {
        let isListening = phase == .listening || phase == .paused
        let isLoading = phase == .loadingEngine || phase == .downloading
        let btnSize = BayaanScale.ms(42)
        let btnRadius = BayaanScale.ms(12)

        HStack {
            if isListening || isLoading {
                controlButton(
                    systemName: "stop.fill",
                    fg: palette.textPrimary,
                    bg: palette.pillFill,
                    size: btnSize,
                    radius: btnRadius,
                    label: RecitationL10n.tr("reader:recitation.stopFollowAlong", engine: engine, language: language, en: "Stop follow-along", ar: "إيقاف المتابعة"),
                    action: onStopRecitation
                )
            } else {
                Spacer().frame(width: btnSize)
            }

            Spacer()

            // Preserve physical left-pointing Quran reading direction `[<< nextAyah] [< nextWord] [mic]`
            // in BOTH LTR and RTL app locales so peek chevrons always point away from the mic leftward.
            HStack(spacing: BayaanScale.ms(10)) {
                if isListening && hideText {
                    controlButton(
                        systemName: "chevron.left.2",
                        fg: palette.textPrimary,
                        bg: palette.pillFill,
                        size: btnSize,
                        radius: btnRadius,
                        label: RecitationL10n.tr("reader:recitation.nextAyah", engine: engine, language: language, en: "Next ayah", ar: "الآية التالية"),
                        action: onPeekNextAyah
                    )
                    controlButton(
                        systemName: "chevron.left",
                        fg: palette.textPrimary,
                        bg: palette.pillFill,
                        size: btnSize,
                        radius: btnRadius,
                        label: RecitationL10n.tr("reader:recitation.nextWord", engine: engine, language: language, en: "Next word", ar: "الكلمة التالية"),
                        action: onPeekNextWord
                    )
                }

                // Exact `RecitationMicButton.tsx:202,222-261`:
                // Static `#FF3B30` mic glyph on subtle `rgba(255,59,48,0.15)` fill (NO solid red fill, NO pulse!).
                let micBg = (isListening || isLoading) ? palette.liveMicRed.opacity(0.15) : palette.pillFill
                let micFg = (isListening || isLoading) ? palette.liveMicRed : palette.textPrimary
                Button {
                    (isListening || isLoading) ? onStopRecitation() : onStartRecitation()
                } label: {
                    Group {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(micFg)
                        } else {
                            Image(systemName: isListening ? "mic.fill" : "mic")
                                .font(.system(size: BayaanScale.ms(20), weight: .medium))
                                .foregroundStyle(micFg)
                        }
                    }
                    .frame(width: btnSize, height: btnSize)
                    .background(micBg, in: RoundedRectangle(cornerRadius: btnRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isLoading
                        ? RecitationL10n.tr("reader:recitation.gettingReady", engine: engine, language: language, en: "Getting ready…", ar: "جارٍ التجهيز…")
                        : (isListening
                            ? RecitationL10n.tr("reader:recitation.listening", engine: engine, language: language, en: "Listening", ar: "يستمع")
                            : RecitationL10n.tr("reader:recitation.recite", engine: engine, language: language, en: "Recite", ar: "تلاوة"))
                )
            }
            .environment(\.layoutDirection, .leftToRight)

            Spacer()

            controlButton(
                systemName: hideText ? "eye.slash" : "eye",
                fg: palette.textPrimary,
                bg: palette.pillFill,
                size: btnSize,
                radius: btnRadius,
                label: hideText
                    ? RecitationL10n.tr("reader:recitation.showText", engine: engine, language: language, en: "Show text", ar: "إظهار النص")
                    : RecitationL10n.tr("reader:recitation.hideText", engine: engine, language: language, en: "Hide text", ar: "إخفاء النص"),
                action: onToggleHideText
            )
        }
        .frame(height: 56)
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(8))
        .background(palette.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.border)
                .frame(height: 0.5)
        }
    }

    private func controlButton(
        systemName: String,
        fg: Color,
        bg: Color,
        size: CGFloat,
        radius: CGFloat,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: BayaanScale.ms(20), weight: .medium))
                .foregroundStyle(fg)
                .frame(width: size, height: size)
                .background(bg, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
