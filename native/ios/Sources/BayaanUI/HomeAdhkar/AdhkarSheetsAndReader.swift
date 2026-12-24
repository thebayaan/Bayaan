import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Adhkar Layout Settings Sheet (`components/sheets/AdhkarLayoutSheet.tsx` 1:1)

public struct AdhkarLayoutSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let engine: any BayaanEngineProtocol
    @Bindable public var settings: AdhkarLayoutSettingsStore

    public init(
        engine: any BayaanEngineProtocol,
        settings: AdhkarLayoutSettingsStore = .shared
    ) {
        self.engine = engine
        self.settings = settings
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            fixedHeightFraction: 0.60,
            dismissAccessibilityIdentifier: "adhkar_layout_sheet_dismiss"
        ) {
            VStack(spacing: 0) {
                Text(AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.title", fallback: language == .ar ? "تخطيط الأذكار" : "Adhkar Layout"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.vertical, BayaanScale.ms(10))

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                        // 1. Arabic Font Size Card
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            sectionHeader(
                                AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.arabicText", fallback: language == .ar ? "النص العربي" : "Arabic Text")
                            )
                            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                                fontSizeControlBlock(
                                    label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.fontSize", fallback: language == .ar ? "حجم الخط" : "Font Size"),
                                    currentSize: settings.arabicFontSize,
                                    sampleText: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ",
                                    isArabic: true,
                                    identifierPrefix: "adhkar_layout_arabic"
                                ) { nextSize in
                                    settings.setArabicFontSize(nextSize, engine: engine)
                                }
                            }
                        }

                        // 2. Translation Toggle + Font Size Card
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            sectionHeader(
                                AdhkarMetadataLookup.t(engine, "common:terms.translation", fallback: language == .ar ? "الترجمة" : "Translation")
                            )
                            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                                toggleRow(
                                    label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.showTranslation", fallback: language == .ar ? "إظهار الترجمة" : "Show Translation"),
                                    isOn: Binding(
                                        get: { settings.showTranslation },
                                        set: { newVal in
                                            if newVal != settings.showTranslation {
                                                settings.toggleTranslation(engine: engine)
                                            }
                                        }
                                    ),
                                    identifier: "adhkar_layout_toggle_translation"
                                )
                                if settings.showTranslation {
                                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                    fontSizeControlBlock(
                                        label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.fontSize", fallback: language == .ar ? "حجم الخط" : "Font Size"),
                                        currentSize: settings.translationFontSize,
                                        sampleText: "In the name of Allah, the Entirely Merciful, the Especially Merciful.",
                                        isArabic: false,
                                        identifierPrefix: "adhkar_layout_translation"
                                    ) { nextSize in
                                        settings.setTranslationFontSize(nextSize, engine: engine)
                                    }
                                }
                            }
                        }

                        // 3. Transliteration Toggle + Font Size Card
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            sectionHeader(
                                AdhkarMetadataLookup.t(engine, "sheets:copy.transliteration", fallback: language == .ar ? "النطق اللاتيني" : "Transliteration")
                            )
                            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                                toggleRow(
                                    label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.showTransliteration", fallback: language == .ar ? "إظهار النطق اللاتيني" : "Show Transliteration"),
                                    isOn: Binding(
                                        get: { settings.showTransliteration },
                                        set: { newVal in
                                            if newVal != settings.showTransliteration {
                                                settings.toggleTransliteration(engine: engine)
                                            }
                                        }
                                    ),
                                    identifier: "adhkar_layout_toggle_transliteration"
                                )
                                if settings.showTransliteration {
                                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                    fontSizeControlBlock(
                                        label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.fontSize", fallback: language == .ar ? "حجم الخط" : "Font Size"),
                                        currentSize: settings.transliterationFontSize,
                                        sampleText: "Bismillahi ar-Rahmani ar-Raheem",
                                        isArabic: false,
                                        isItalic: true,
                                        identifierPrefix: "adhkar_layout_transliteration"
                                    ) { nextSize in
                                        settings.setTransliterationFontSize(nextSize, engine: engine)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                    .padding(.bottom, BayaanScale.ms(24))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("adhkar_layout_sheet")
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
            .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: language))
            .foregroundStyle(theme.textSecondary.opacity(0.75))
            .padding(.leading, BayaanScale.ms(4))
    }

    private func toggleRow(label: String, isOn: Binding<Bool>, identifier: String) -> some View {
        HStack {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(theme.primary)
                .scaleEffect(0.80)
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.vertical, BayaanScale.ms(10))
    }

    private func fontSizeControlBlock(
        label: String,
        currentSize: CGFloat,
        sampleText: String,
        isArabic: Bool,
        isItalic: Bool = false,
        identifierPrefix: String,
        onChange: @escaping (CGFloat) -> Void
    ) -> some View {
        let step = AdhkarLayoutSettingsStore.displayValue(forActualFontSize: currentSize)
        let canDec = step > AdhkarLayoutSettingsStore.displayMin
        let canInc = step < AdhkarLayoutSettingsStore.displayMax

        return VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
            HStack {
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                    .foregroundStyle(theme.text)

                Spacer()

                HStack(spacing: BayaanScale.ms(14)) {
                    Button {
                        guard canDec else { return }
                        onChange(AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: step - 1))
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                            .foregroundStyle(canDec ? theme.text : theme.textSecondary.opacity(0.45))
                            .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canDec)
                    .accessibilityIdentifier("\(identifierPrefix)_minus")

                    Text(engine.formatNumber(Int64(step)))
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .monospacedDigit()
                        .foregroundStyle(theme.text)
                        .frame(minWidth: BayaanScale.ms(24))

                    Button {
                        guard canInc else { return }
                        onChange(AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: step + 1))
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                            .foregroundStyle(canInc ? theme.text : theme.textSecondary.opacity(0.45))
                            .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canInc)
                    .accessibilityIdentifier("\(identifierPrefix)_plus")
                }
            }

            Group {
                if isArabic {
                    Text(sampleText)
                        .font(MushafFontLoader.shared.scheherazadeRegularFont(size: BayaanScale.ms(currentSize)))
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .rightToLeft)
                } else {
                    let base = Text(sampleText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(currentSize), weight: .regular, language: language))
                        .foregroundStyle(isItalic ? theme.textSecondary : theme.text)
                    (isItalic ? base.italic() : base)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .padding(BayaanScale.ms(12))
            .background(
                theme.text.opacity(0.03),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
            )
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.vertical, BayaanScale.ms(12))
    }
}

// MARK: - Adhkar Copy Options Sheet (`components/sheets/AdhkarCopyOptionsSheet.tsx` 1:1)

public struct AdhkarCopyOptionsSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let dhikr: DhikrItem
    public let engine: any BayaanEngineProtocol
    public let onCopied: () -> Void

    @State private var includeArabic: Bool = true
    @State private var includeTranslation: Bool = false
    @State private var includeTransliteration: Bool = false

    public init(
        dhikr: DhikrItem,
        engine: any BayaanEngineProtocol,
        onCopied: @escaping () -> Void = {}
    ) {
        self.dhikr = dhikr
        self.engine = engine
        self.onCopied = onCopied
    }

    private var hasTransliteration: Bool {
        !dhikr.transliteration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasTranslation: Bool {
        !dhikr.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canCopy: Bool {
        includeArabic
            || (includeTransliteration && hasTransliteration)
            || (includeTranslation && hasTranslation)
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "adhkar_copy_sheet_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                VStack(spacing: BayaanScale.ms(4)) {
                    Text(AdhkarMetadataLookup.t(engine, "sheets:copy.optionsTitle", fallback: language == .ar ? "خيارات النسخ" : "Copy Options"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                    Text(AdhkarMetadataLookup.t(engine, "sheets:copy.optionsSubtitle", fallback: language == .ar ? "اختر ما تريد نسخه" : "Select what to copy"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, BayaanScale.ms(4))

                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                    checkboxRow(
                        label: AdhkarMetadataLookup.t(engine, "sheets:copy.arabic", fallback: language == .ar ? "النص العربي" : "Arabic"),
                        checked: includeArabic,
                        identifier: "adhkar_copy_option_arabic"
                    ) {
                        includeArabic.toggle()
                    }

                    if hasTranslation {
                        BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                        checkboxRow(
                            label: AdhkarMetadataLookup.t(engine, "common:terms.translation", fallback: language == .ar ? "الترجمة" : "Translation"),
                            checked: includeTranslation,
                            identifier: "adhkar_copy_option_translation"
                        ) {
                            includeTranslation.toggle()
                        }
                    }

                    if hasTransliteration {
                        BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                        checkboxRow(
                            label: AdhkarMetadataLookup.t(engine, "sheets:copy.transliteration", fallback: language == .ar ? "النطق اللاتيني" : "Transliteration"),
                            checked: includeTransliteration,
                            identifier: "adhkar_copy_option_transliteration"
                        ) {
                            includeTransliteration.toggle()
                        }
                    }
                }
                .padding(.horizontal, BayaanScale.ms(16))

                Button(action: performCopy) {
                    Text(AdhkarMetadataLookup.t(engine, "sheets:copy.copyToClipboard", fallback: language == .ar ? "نسخ إلى الحافظة" : "Copy to Clipboard"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(13))
                        .background(
                            canCopy ? theme.text : theme.text.opacity(0.25),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canCopy)
                .padding(.horizontal, BayaanScale.ms(16))
                .accessibilityIdentifier("adhkar_copy_confirm_button")
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("adhkar_copy_options_sheet")
        }
    }

    private func checkboxRow(
        label: String,
        checked: Bool,
        identifier: String,
        onToggle: @escaping () -> Void
    ) -> some View {
        Button(action: onToggle) {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: BayaanScale.ms(20), weight: .medium))
                    .foregroundStyle(checked ? theme.primary : theme.textSecondary)
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .medium, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func performCopy() {
        var parts: [String] = []
        if includeArabic {
            let cleaned = engine.adhkarCopyText(dhikr.arabic)
            parts.append(cleaned.isEmpty ? dhikr.arabic : cleaned)
        }
        if includeTranslation && hasTranslation {
            let cleaned = engine.adhkarTranslationCopyText(dhikr.translation)
            parts.append(cleaned.isEmpty ? dhikr.translation : cleaned)
        }
        if includeTransliteration && hasTransliteration {
            let cleaned = engine.adhkarCopyText(dhikr.transliteration)
            parts.append(cleaned.isEmpty ? dhikr.transliteration : cleaned)
        }
        let finalText = parts.joined(separator: "\n\n")
        #if os(iOS)
        UIPasteboard.general.string = finalText
        BayaanHaptics.impact(.light)
        #endif
        onCopied()
        dismiss()
    }
}

// MARK: - Adhkar Audio Controls Dock (`components/adhkar/AdhkarAudioControls.tsx` 1:1)

public struct AdhkarAudioControlsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let listId: String
    public let dhikr: DhikrItem
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var coordinator: AdhkarPlaybackCoordinator
    public let isSaved: Bool
    public let onToggleSave: () -> Void
    public let onOpenCopy: () -> Void
    public let onShare: () -> Void
    public let onOpenLayout: () -> Void

    @State private var clockPositionSec: Double = 0
    @State private var clockDurationSec: Double = 0
    @State private var clockToken: UUID?
    @GestureState private var isScrubbing: Bool = false
    @State private var scrubPositionSec: Double = 0
    @State private var hasAudio: Bool

    public init(
        listId: String,
        dhikr: DhikrItem,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        coordinator: AdhkarPlaybackCoordinator = .shared,
        isSaved: Bool,
        onToggleSave: @escaping () -> Void,
        onOpenCopy: @escaping () -> Void,
        onShare: @escaping () -> Void,
        onOpenLayout: @escaping () -> Void
    ) {
        self.listId = listId
        self.dhikr = dhikr
        self.engine = engine
        self.player = player
        self.coordinator = coordinator
        self.isSaved = isSaved
        self.onToggleSave = onToggleSave
        self.onOpenCopy = onOpenCopy
        self.onShare = onShare
        self.onOpenLayout = onOpenLayout
        self._hasAudio = State(
            initialValue: (dhikr.audioFile?.isEmpty == false) || (dhikr.audioUrl?.isEmpty == false)
        )
    }

    private var isCurrentTrack: Bool {
        coordinator.isDhikrCurrent(listId: listId, dhikrId: dhikr.id)
    }

    private var isPlayingTrack: Bool {
        coordinator.isDhikrPlaying(listId: listId, dhikrId: dhikr.id)
    }

    private var isLoadingTrack: Bool {
        isCurrentTrack && coordinator.session?.status == .loading
    }

    private var isPlayAllActive: Bool {
        coordinator.session?.listId == listId && coordinator.session?.mode == .all
    }

    private var isRepeatOn: Bool {
        coordinator.isRepeatActive(listId: listId, dhikrId: dhikr.id)
    }

    public var body: some View {
        let effectiveDuration = max(0, isCurrentTrack ? (clockDurationSec > 0 ? clockDurationSec : (coordinator.session?.durationSec ?? 0)) : 0)
        let displayedPosition = isScrubbing ? scrubPositionSec : (isCurrentTrack ? clockPositionSec : 0)
        let canScrub = hasAudio && isCurrentTrack && effectiveDuration > 0.25
        let progress = canScrub ? min(1.0, max(0.0, displayedPosition / effectiveDuration)) : 0.0

        VStack(spacing: 0) {
            // Exact `AdhkarAudioControls.tsx` progress slider row (fixed `ms(40)` height, visible even when idle)
            if hasAudio {
                GeometryReader { proxy in
                    let width = max(1, proxy.size.width)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.text.opacity(0.30))
                            .frame(height: BayaanScale.ms(4))
                        if progress > 0 {
                            Capsule()
                                .fill(theme.text)
                                .frame(width: width * CGFloat(progress), height: BayaanScale.ms(4))
                        }
                        if isScrubbing {
                            Circle()
                                .fill(theme.text)
                                .frame(width: BayaanScale.ms(14), height: BayaanScale.ms(14))
                                .offset(x: max(0, min(width - BayaanScale.ms(14), width * CGFloat(progress) - BayaanScale.ms(7))))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isScrubbing) { _, state, _ in
                                if canScrub {
                                    state = true
                                }
                            }
                            .onChanged { value in
                                guard canScrub else { return }
                                let ratio = min(1.0, max(0.0, Double(value.location.x / width)))
                                scrubPositionSec = ratio * effectiveDuration
                            }
                            .onEnded { value in
                                guard canScrub else { return }
                                let ratio = min(1.0, max(0.0, Double(value.location.x / width)))
                                let target = ratio * effectiveDuration
                                clockPositionSec = target
                                coordinator.seek(toSeconds: target, engine: engine, player: player)
                            }
                    )
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(height: BayaanScale.ms(40))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(scrubberLabel)
                .accessibilityValue(scrubberValue(progress: progress))
                .accessibilityAdjustableAction { direction in
                    step(direction, from: displayedPosition, duration: effectiveDuration)
                }
                .accessibilityHidden(!canScrub)
                .accessibilityIdentifier("dhikr_reader_scrubber")
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(8))
            }

            // Centered `buttonsRow` (`gap: ms(4)`, NO Spacer, ms(36)xms(36) ms(10)-radius rounded square Play)
            HStack(spacing: BayaanScale.ms(4)) {
                if hasAudio {
                    Button {
                        if isCurrentTrack {
                            coordinator.toggle(engine: engine, player: player)
                        } else {
                            coordinator.pressCard(
                                listId: listId,
                                dhikrId: dhikr.id,
                                engine: engine,
                                player: player
                            )
                        }
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                .fill(theme.text)
                            if isLoadingTrack {
                                ProgressView()
                                    .tint(theme.background)
                                    .scaleEffect(0.70)
                            } else {
                                BayaanIconView(
                                    isPlayingTrack ? .pause : .play,
                                    size: BayaanScale.ms(14),
                                    color: theme.background
                                )
                                .padding(.leading, isPlayingTrack ? 0 : BayaanScale.ms(2))
                                .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
                    .accessibilityLabel(
                        isPlayingTrack
                            ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.pauseAudio", fallback: language == .ar ? "إيقاف الصوت مؤقتًا" : "Pause audio")
                            : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.playAudio", fallback: language == .ar ? "تشغيل الصوت" : "Play audio")
                    )
                    .accessibilityIdentifier("dhikr_reader_play_button")

                    // Repeat button strictly hidden during Play-All mode (`AdhkarAudioControls.tsx:265-288`)
                    if !isPlayAllActive {
                        Button {
                            coordinator.toggleRepeat(
                                listId: listId,
                                dhikrId: dhikr.id,
                                engine: engine,
                                player: player
                            )
                        } label: {
                            BayaanIconView(
                                .repeat,
                                size: BayaanScale.ms(20),
                                color: isRepeatOn ? theme.text : theme.textSecondary
                            )
                            .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                            .background(
                                isRepeatOn ? theme.text.opacity(0.125) : Color.clear,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            isRepeatOn
                                ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.disableRepeat", fallback: language == .ar ? "إيقاف التكرار" : "Disable repeat")
                                : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.enableRepeat", fallback: language == .ar ? "تفعيل التكرار" : "Enable repeat")
                        )
                        .accessibilityAddTraits(isRepeatOn ? .isSelected : [])
                        .accessibilityIdentifier("dhikr_reader_repeat_toggle")
                    }
                }

                HStack(spacing: 0) {
                    Button(action: onOpenCopy) {
                        BayaanIconView(.copy, size: BayaanScale.ms(18), color: theme.textSecondary)
                            .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.copyArabic", fallback: language == .ar ? "نسخ النص العربي" : "Copy Arabic text")
                    )
                    .accessibilityIdentifier("dhikr_reader_copy_button")

                    Button(action: onToggleSave) {
                        Group {
                            if isSaved {
                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: BayaanScale.ms(18), weight: .regular))
                                    .foregroundStyle(theme.text)
                            } else {
                                BayaanExtendedIconView(
                                    .featherBookmark,
                                    size: BayaanScale.ms(18),
                                    color: theme.textSecondary
                                )
                            }
                        }
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        isSaved
                            ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.removeBookmark", fallback: language == .ar ? "إزالة العلامة المرجعية" : "Remove bookmark")
                            : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.addBookmark", fallback: language == .ar ? "إضافة علامة مرجعية" : "Add bookmark")
                    )
                    .accessibilityAddTraits(isSaved ? .isSelected : [])
                    .accessibilityIdentifier("dhikr_reader_bookmark_button")

                    Button(action: onShare) {
                        BayaanExtendedIconView(
                            .featherShare,
                            size: BayaanScale.ms(18),
                            color: theme.textSecondary
                        )
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.shareDhikr", fallback: language == .ar ? "مشاركة الذكر" : "Share dhikr")
                    )
                    .accessibilityIdentifier("dhikr_reader_share_button")

                    Button(action: onOpenLayout) {
                        BayaanExtendedIconView(
                            .featherSliders,
                            size: BayaanScale.ms(18),
                            color: theme.textSecondary
                        )
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.layoutSettings", fallback: language == .ar ? "إعدادات العرض" : "Layout settings")
                    )
                    .accessibilityIdentifier("dhikr_reader_layout_button")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .task(id: "\(listId)|\(dhikr.id)") {
            let eng = engine
            let superId: String? = listId == "saved" ? nil : listId
            let dhikrId = dhikr.id
            let fallback = (dhikr.audioFile?.isEmpty == false) || (dhikr.audioUrl?.isEmpty == false)
            let resolved: Bool = await Task.detached(priority: .userInitiated) {
                if let detailed = try? eng.resolveAdhkarAudioDetailed(superId: superId, dhikrId: dhikrId) {
                    return (detailed.audioFile?.isEmpty == false) || (detailed.remoteUrl?.isEmpty == false)
                }
                return fallback
            }.value
            guard !Task.isCancelled else { return }
            if hasAudio != resolved {
                hasAudio = resolved
            }
        }
        .onAppear {
            seedFromCoordinatorSession()
            attachTimeClock()
        }
        .onChange(of: coordinator.sessionRevision) { _, _ in
            seedFromCoordinatorSession()
        }
        .onChange(of: isCurrentTrack) { _, _ in
            seedFromCoordinatorSession()
        }
        .onDisappear {
            detachTimeClock()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dhikr_audio_controls")
    }

    private func seedFromCoordinatorSession() {
        guard isCurrentTrack, let session = coordinator.session else {
            clockPositionSec = 0
            clockDurationSec = 0
            return
        }
        let expectedTrackId = "adhkar:\(dhikr.id)"
        if player.activeChannel == .adhkar,
           (player.currentTrackSummary == nil || player.currentTrackSummary?.id == expectedTrackId)
        {
            let liveMs = player.playbackState.positionMs
            let posMs = liveMs > 0 ? liveMs : player.timeClock.positionMs
            let durMs = max(player.effectiveDurationMs, player.timeClock.durationMs)
            clockPositionSec = posMs > 0 ? Double(posMs) / 1000.0 : session.positionSec
            clockDurationSec = durMs > 0 ? Double(durMs) / 1000.0 : (session.durationSec ?? 0)
        } else {
            clockPositionSec = session.positionSec
            clockDurationSec = session.durationSec ?? 0
        }
    }

    private func attachTimeClock() {
        guard clockToken == nil else { return }
        let expectedTrackId = "adhkar:\(dhikr.id)"
        clockToken = player.timeClock.addObserver { posMs, durMs in
            guard isCurrentTrack,
                  player.activeChannel == .adhkar,
                  (player.currentTrackSummary == nil || player.currentTrackSummary?.id == expectedTrackId)
            else { return }
            clockPositionSec = Double(posMs) / 1000.0
            if durMs > 0 {
                clockDurationSec = Double(durMs) / 1000.0
            }
        }
    }

    private func detachTimeClock() {
        if let token = clockToken {
            player.timeClock.removeObserver(token)
            clockToken = nil
        }
    }

    private var scrubberLabel: String {
        AdhkarMetadataLookup.t(
            engine,
            "player:adhkar.a11y.playbackPosition",
            fallback: language == .ar ? "موضع التشغيل" : "Playback position"
        )
    }

    private func scrubberValue(progress: Double) -> String {
        let percent = engine.formatNumber(Int64((progress * 100).rounded()))
        return AdhkarMetadataLookup.tWith(
            engine,
            "player:adhkar.tasbeeh.percent",
            params: [TranslationParam(key: "value", value: percent)],
            fallback: language == .ar ? "\(percent)٪" : "\(percent)%"
        )
    }

    private func step(_ direction: AccessibilityAdjustmentDirection, from position: Double, duration: Double) {
        guard direction == .increment || direction == .decrement, duration > 0 else { return }
        let target = AdhkarReaderMetrics.steppedPosition(
            from: position,
            duration: duration,
            forward: direction == .increment
        )
        clockPositionSec = target
        coordinator.seek(toSeconds: target, engine: engine, player: player)
    }
}

// MARK: - Dhikr Reader Pager Screen (`components/adhkar/DhikrReader.tsx` 1:1)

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
        self.initialIndex = max(0, min(initialIndex, max(0, items.count - 1)))
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.settings = settings
        self.coordinator = coordinator
        self.onSavedChanged = onSavedChanged
        self._currentIndex = State(initialValue: max(0, min(initialIndex, max(0, items.count - 1))))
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
            // Once per reader: onAppear also runs when a pushed screen is popped.
            if !hasOpened {
                hasOpened = true
                coordinator.clearArmedRepeat()
            }
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
        }
        .onDisappear {
            copiedToastTask?.cancel()
            copiedToastTask = nil
        }
        .onChange(of: currentIndex) { _, newIndex in
            guard newIndex >= 0 && newIndex < items.count else { return }
            coordinator.onReaderSwiped(
                listId: listId,
                dhikrId: items[newIndex].id,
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

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                // 1. Neutral top Repeat Count pill badge — strictly shown ONLY when `repeatCount > 1` (`DhikrReader.tsx:116-124`)
                if dhikr.repeatCount > 1 {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            showTasbeehCounter.toggle()
                        }
                    } label: {
                        Text(
                            AdhkarMetadataLookup.tPlural(
                                engine,
                                "player:adhkar.reciteTimes",
                                count: Int64(dhikr.repeatCount),
                                fallback: language == .ar
                                    ? (dhikr.repeatCount == 1 ? "تُقال مرة واحدة" : (dhikr.repeatCount == 2 ? "تُقال مرتين" : "تُقال \(dhikr.repeatCount) مرات"))
                                    : (dhikr.repeatCount == 1 ? "Recite 1 time" : "Recite \(dhikr.repeatCount) times")
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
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
                    .accessibilityIdentifier("dhikr_reader_repeat_badge")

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
                    onOpenLayout: onOpenLayout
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
                        isMiniPlayerVisible: player.isMiniPlayerVisible,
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

// MARK: - Category Detail View (All 134 Sub-Categories, 2-Up iPad Rows, Play-All & Jump Pill)

public struct AdhkarCategoryDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let superCategory: AdhkarSuperCategoryModel
    public let initialDhikrId: String?
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var coordinator: AdhkarPlaybackCoordinator
    @Bindable public var settings: AdhkarLayoutSettingsStore
    /// `nil` uses the width of the pane for the breakpoints.
    public let windowWidth: CGFloat?
    public let isTabletShell: Bool
    /// `false` scrolls the list to `initialDhikrId` instead of opening the reader on it.
    public let openReader: Bool

    private struct CategorySectionGroup: Identifiable {
        let id: String
        let title: String
        let items: [(globalIndex: Int, localIndex: Int, dhikr: DhikrItem)]
    }

    @State private var superCategoryModel: SuperCategoryAdhkarModel?
    @State private var items: [DhikrItem] = []
    @State private var selectedReaderIndex: Int?
    @State private var visibleDhikrIds: Set<String> = []
    /// The last cards that were visible. A card taller than the screen leaves `visibleDhikrIds` empty.
    @State private var headerDhikrIds: Set<String> = []
    @State private var hasAutoOpenedInitialDhikr = false
    @State private var focusedDhikrId: String?

    public init(
        superCategory: AdhkarSuperCategoryModel,
        initialDhikrId: String? = nil,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        coordinator: AdhkarPlaybackCoordinator = .shared,
        settings: AdhkarLayoutSettingsStore = .shared,
        windowWidth: CGFloat? = nil,
        isTabletShell: Bool = false,
        openReader: Bool = true
    ) {
        self.windowWidth = windowWidth
        self.isTabletShell = isTabletShell
        self.openReader = openReader
        self.superCategory = superCategory
        self.initialDhikrId = initialDhikrId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.coordinator = coordinator
        self.settings = settings
    }

    private var displayTitle: String {
        AdhkarMetadataLookup.superCategoryDisplayTitle(superCategory, language: language)
    }

    /// Reconstructs exact sub-category sections directly from Rust `getAdhkarForSuperCategory`.
    private var groupedSections: [CategorySectionGroup] {
        if let model = superCategoryModel, !model.categoryGroups.isEmpty {
            var offset = 0
            return model.categoryGroups.enumerated().map { idx, group in
                let mapped: [(globalIndex: Int, localIndex: Int, dhikr: DhikrItem)] = group.adhkar.enumerated().map { localIdx, dhikr in
                    let entry = (globalIndex: offset, localIndex: localIdx, dhikr: dhikr)
                    offset += 1
                    return entry
                }
                return CategorySectionGroup(
                    id: "\(group.categoryId)-\(idx)",
                    title: AdhkarLocalizedShortTitle.localizedTitle(
                        rawTitle: group.categoryTitle,
                        shortTitle: group.shortTitle.isEmpty
                            ? engine.adhkarShortenCategoryTitle(group.categoryTitle)
                            : group.shortTitle,
                        engine: engine
                    ),
                    items: mapped
                )
            }
        }
        return [
            CategorySectionGroup(
                id: superCategory.id,
                title: displayTitle,
                items: items.enumerated().map { (globalIndex: $0.offset, localIndex: $0.offset, dhikr: $0.element) }
            ),
        ]
    }

    private var isMultiCategory: Bool {
        groupedSections.count > 1
    }

    private var activeVisibleSubcategorySubtitle: String? {
        guard isMultiCategory else { return nil }
        for section in groupedSections {
            if section.items.contains(where: { headerDhikrIds.contains($0.dhikr.id) }) {
                return section.title
            }
        }
        return groupedSections.first?.title
    }

    private var jumpTargetInfo: (dhikrId: String, direction: AdhkarJumpDirection, isPlaying: Bool)? {
        guard let session = coordinator.session,
              session.listId == superCategory.id,
              let current = coordinator.currentItem,
              let playingIdx = items.firstIndex(where: { $0.id == current.dhikrId })
        else {
            return nil
        }
        let visibleIndices = items.enumerated().compactMap { visibleDhikrIds.contains($0.element.id) ? $0.offset : nil }
        guard let direction = AdhkarListRows.jumpDirection(visible: visibleIndices, target: playingIdx) else {
            return nil
        }
        return (current.dhikrId, direction, session.status == .playing)
    }

    public var body: some View {
        GeometryReader { proxy in
            let layout = AdhkarPaneLayout(
                paneWidth: proxy.size.width,
                windowWidth: windowWidth,
                isTabletShell: isTabletShell
            )
            let isTwoColumn = layout.isTwoColumn
            let horizontalInset: CGFloat = layout.isTablet ? layout.margin : BayaanScale.ms(16)
            let playAllState = coordinator.playAllButtonState(listId: superCategory.id, engine: engine)

            ScrollViewReader { scrollProxy in
                ZStack(alignment: .top) {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                            // Top action row: count + Play All button
                            HStack(spacing: BayaanScale.ms(10)) {
                                Text(
                                    AdhkarMetadataLookup.tPlural(
                                        engine,
                                        "player:adhkar.dhikrCount",
                                        count: Int64(items.count),
                                        fallback: language == .ar
                                            ? (items.count == 1 ? "ذكر واحد" : (items.count == 2 ? "ذكران" : "\(items.count) أذكار"))
                                            : (items.count == 1 ? "1 dhikr" : "\(items.count) adhkar")
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary)
                                Spacer()
                                if !items.isEmpty {
                                    AdhkarPlayAllButtonView(state: playAllState, engine: engine) {
                                        let wasIdle = (playAllState == .idle)
                                        coordinator.pressPlayAll(
                                            listId: superCategory.id,
                                            engine: engine,
                                            player: player
                                        )
                                        if wasIdle,
                                           let firstPlayableId = coordinator.currentItem?.dhikrId,
                                           let idx = items.firstIndex(where: { $0.id == firstPlayableId })
                                        {
                                            selectedReaderIndex = idx
                                        }
                                    }
                                }
                            }
                            .padding(.top, BayaanScale.ms(6))
                            .padding(.bottom, BayaanScale.ms(4))

                            if isMultiCategory {
                                ForEach(groupedSections) { section in
                                    AdhkarCategorySectionHeaderView(title: section.title)
                                    dhikrItemsBlock(section.items, isTwoColumn: isTwoColumn, gap: layout.gap)
                                }
                            } else {
                                let indexed = items.enumerated().map { (globalIndex: $0.offset, localIndex: $0.offset, dhikr: $0.element) }
                                dhikrItemsBlock(indexed, isTwoColumn: isTwoColumn, gap: layout.gap)
                            }

                            Spacer(minLength: 108)
                        }
                        .padding(.horizontal, horizontalInset)
                        .frame(maxWidth: isTwoColumn ? .infinity : 720)
                        .frame(maxWidth: .infinity)
                    }
                    .task(id: focusedDhikrId) {
                        await scrollToFocusedDhikr(scrollProxy, isTwoColumn: isTwoColumn)
                    }

                    if let jump = jumpTargetInfo {
                        AdhkarJumpPillView(direction: jump.direction, isPlaying: jump.isPlaying, engine: engine) {
                            guard let target = scrollTarget(for: jump.dhikrId, isTwoColumn: isTwoColumn) else { return }
                            withAnimation(.easeInOut(duration: 0.30)) {
                                scrollProxy.scrollTo(target, anchor: .top)
                            }
                        }
                        .padding(.top, BayaanScale.ms(8))
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: BayaanScale.ms(1)) {
                    Text(displayTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    if let sub = activeVisibleSubcategorySubtitle {
                        Text(sub)
                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    let url = engine.shareAdhkarUrl(superId: superCategory.id)
                    BayaanSystemSharePresenter.present(items: [URL(string: url) ?? url])
                } label: {
                    BayaanExtendedIconView(.featherShare, size: BayaanScale.ms(20), color: theme.text)
                }
                .accessibilityLabel(
                    "\(AdhkarMetadataLookup.t(engine, "common:actions.share", fallback: language == .ar ? "مشاركة" : "Share")) \(displayTitle)"
                )
                .accessibilityIdentifier("adhkar_category_share_button")
            }
        }
        .navigationDestination(item: $selectedReaderIndex) { startIndex in
            DhikrReaderPagerScreen(
                listId: superCategory.id,
                listTitle: displayTitle,
                superCategory: superCategory,
                items: items,
                initialIndex: startIndex,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                settings: settings,
                coordinator: coordinator
            )
        }
        .onAppear {
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
            if items.isEmpty {
                if let model = try? engine.getAdhkarForSuperCategory(superId: superCategory.id),
                   !model.categoryGroups.isEmpty
                {
                    superCategoryModel = model
                    items = model.categoryGroups.flatMap(\.adhkar)
                } else {
                    items = engine.dhikrItems(categoryId: superCategory.id)
                }
            }
            if !hasAutoOpenedInitialDhikr,
               let targetId = initialDhikrId,
               let idx = items.firstIndex(where: { $0.id == targetId })
            {
                hasAutoOpenedInitialDhikr = true
                if openReader {
                    selectedReaderIndex = idx
                } else if idx > 0 {
                    focusedDhikrId = targetId
                }
            }
        }
        .onChange(of: language) { _, next in
            settings.applyLanguage(next)
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adhkar_category_detail_\(superCategory.id)")
    }

    private func scrollTarget(for dhikrId: String, isTwoColumn: Bool) -> String? {
        AdhkarListRows.scrollTarget(dhikrId: dhikrId, sections: groupedSections.map { $0.items.map(\.dhikr.id) }, isTwoColumn: isTwoColumn)
    }

    /// Puts the dhikr of a `?dhikr=` link at the top of the list.
    private func scrollToFocusedDhikr(_ proxy: ScrollViewProxy, isTwoColumn: Bool) async {
        guard let dhikrId = focusedDhikrId,
              let target = scrollTarget(for: dhikrId, isTwoColumn: isTwoColumn)
        else { return }
        // The rows exist after this update. The second pass corrects the first, which used
        // estimated heights for the rows above.
        await Task.yield()
        proxy.scrollTo(target, anchor: .top)
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled else { return }
        proxy.scrollTo(target, anchor: .top)
        focusedDhikrId = nil
    }

    private func setCardVisible(_ dhikrId: String, _ visible: Bool) {
        guard visibleDhikrIds.contains(dhikrId) != visible else { return }
        if visible {
            visibleDhikrIds.insert(dhikrId)
        } else {
            visibleDhikrIds.remove(dhikrId)
        }
        if !visibleDhikrIds.isEmpty {
            headerDhikrIds = visibleDhikrIds
        }
    }

    @ViewBuilder
    private func dhikrItemsBlock(
        _ indexedItems: [(globalIndex: Int, localIndex: Int, dhikr: DhikrItem)],
        isTwoColumn: Bool,
        gap: CGFloat
    ) -> some View {
        if isTwoColumn {
            let rows = AdhkarListRows.pairs(indexedItems) { $0.dhikr.id }
            LazyVStack(spacing: gap) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(row.entries, id: \.dhikr.id) { entry in
                            cardView(entry: entry, fillHeight: true)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        if row.entries.count == 1 {
                            Color.clear
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            LazyVStack(spacing: BayaanScale.ms(12)) {
                ForEach(indexedItems, id: \.dhikr.id) { entry in
                    cardView(entry: entry, fillHeight: false)
                }
            }
        }
    }

    private func cardView(
        entry: (globalIndex: Int, localIndex: Int, dhikr: DhikrItem),
        fillHeight: Bool
    ) -> some View {
        let dhikr = entry.dhikr
        return DhikrListItemCardView(
            dhikr: dhikr,
            indexNumber: entry.localIndex + 1,
            isCurrent: coordinator.isDhikrCurrent(listId: superCategory.id, dhikrId: dhikr.id),
            isPlaying: coordinator.isDhikrPlaying(listId: superCategory.id, dhikrId: dhikr.id),
            showTranslation: settings.showTranslation,
            fillHeight: fillHeight,
            quranStyle: settings.quranStyle,
            engine: engine
        ) {
            selectedReaderIndex = entry.globalIndex
        }
        .id(dhikr.id)
        .modifier(AdhkarCardVisibilityModifier { visible in
            setCardVisible(dhikr.id, visible)
        })
    }
}

// MARK: - Saved Adhkar List View (`app/(tabs)/(a.home)/adhkar/saved/index.tsx` 1:1)

public struct SavedAdhkarListView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let initialDhikrId: String?
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var coordinator: AdhkarPlaybackCoordinator
    @Bindable public var settings: AdhkarLayoutSettingsStore
    /// `nil` uses the width of the pane for the breakpoints.
    public let windowWidth: CGFloat?
    public let isTabletShell: Bool
    /// `false` scrolls the list to `initialDhikrId` instead of opening the reader on it.
    public let openReader: Bool

    @State private var savedItems: [DhikrItem] = []
    @State private var selectedReaderIndex: Int?
    @State private var visibleDhikrIds: Set<String> = []
    @State private var hasAutoOpenedInitial = false
    @State private var focusedDhikrId: String?

    public init(
        initialDhikrId: String? = nil,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        coordinator: AdhkarPlaybackCoordinator = .shared,
        settings: AdhkarLayoutSettingsStore = .shared,
        windowWidth: CGFloat? = nil,
        isTabletShell: Bool = false,
        openReader: Bool = true
    ) {
        self.windowWidth = windowWidth
        self.isTabletShell = isTabletShell
        self.openReader = openReader
        self.initialDhikrId = initialDhikrId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.coordinator = coordinator
        self.settings = settings
    }

    private var jumpTargetInfo: (dhikrId: String, direction: AdhkarJumpDirection, isPlaying: Bool)? {
        guard let session = coordinator.session,
              session.listId == "saved",
              let current = coordinator.currentItem,
              let playingIdx = savedItems.firstIndex(where: { $0.id == current.dhikrId })
        else {
            return nil
        }
        let visibleIndices = savedItems.enumerated().compactMap { visibleDhikrIds.contains($0.element.id) ? $0.offset : nil }
        guard let direction = AdhkarListRows.jumpDirection(visible: visibleIndices, target: playingIdx) else {
            return nil
        }
        return (current.dhikrId, direction, session.status == .playing)
    }

    public var body: some View {
        GeometryReader { proxy in
            let layout = AdhkarPaneLayout(
                paneWidth: proxy.size.width,
                windowWidth: windowWidth,
                isTabletShell: isTabletShell
            )
            let isTwoColumn = layout.isTwoColumn
            let horizontalInset: CGFloat = layout.isTablet ? layout.margin : BayaanScale.ms(16)
            let playAllState = coordinator.playAllButtonState(listId: "saved", engine: engine)

            ScrollViewReader { scrollProxy in
                ZStack(alignment: .top) {
                    if savedItems.isEmpty {
                        VStack(spacing: BayaanScale.ms(12)) {
                            Image(systemName: "bookmark")
                                .font(.system(size: BayaanScale.ms(38), weight: .light))
                                .foregroundStyle(theme.textSecondary.opacity(0.65))
                            Text(AdhkarMetadataLookup.t(engine, "home:adhkar.noSavedYet", fallback: language == .ar ? "لا توجد أذكار محفوظة بعد" : "No saved adhkar yet"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .semibold, language: language))
                                .foregroundStyle(theme.text)
                            Text(AdhkarMetadataLookup.t(engine, "home:adhkar.noSavedHint", fallback: language == .ar ? "اضغط على أيقونة الحفظ في أي ذكر لحفظه هنا" : "Tap the bookmark icon on any dhikr to save it here"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, BayaanScale.ms(32))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                                HStack {
                                    Text(
                                        AdhkarMetadataLookup.tPlural(
                                            engine,
                                            "home:adhkar.count",
                                            count: Int64(savedItems.count),
                                            fallback: language == .ar
                                                ? (savedItems.count == 1 ? "ذكر واحد" : (savedItems.count == 2 ? "ذكران" : "\(savedItems.count) أذكار"))
                                                : "\(savedItems.count) adhkar"
                                        )
                                    )
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                    Spacer()
                                    AdhkarPlayAllButtonView(state: playAllState, engine: engine) {
                                        let wasIdle = (playAllState == .idle)
                                        coordinator.pressPlayAll(
                                            listId: "saved",
                                            engine: engine,
                                            player: player
                                        )
                                        if wasIdle,
                                           let firstPlayableId = coordinator.currentItem?.dhikrId,
                                           let idx = savedItems.firstIndex(where: { $0.id == firstPlayableId })
                                        {
                                            selectedReaderIndex = idx
                                        }
                                    }
                                }
                                .padding(.top, BayaanScale.ms(6))
                                .padding(.bottom, BayaanScale.ms(4))

                                let indexed = Array(savedItems.enumerated().map { ($0.offset, $0.element) })
                                if isTwoColumn {
                                    let rows = AdhkarListRows.pairs(indexed) { $0.1.id }
                                    LazyVStack(spacing: layout.gap) {
                                        ForEach(rows) { row in
                                            HStack(alignment: .top, spacing: layout.gap) {
                                                ForEach(row.entries, id: \.1.id) { entry in
                                                    savedCard(entry: entry, fillHeight: true)
                                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                                }
                                                if row.entries.count == 1 {
                                                    Color.clear.frame(maxWidth: .infinity)
                                                }
                                            }
                                            .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                } else {
                                    LazyVStack(spacing: BayaanScale.ms(12)) {
                                        ForEach(indexed, id: \.1.id) { entry in
                                            savedCard(entry: entry, fillHeight: false)
                                        }
                                    }
                                }

                                Spacer(minLength: 108)
                            }
                            .padding(.horizontal, horizontalInset)
                            .frame(maxWidth: isTwoColumn ? .infinity : 720)
                            .frame(maxWidth: .infinity)
                        }
                        .task(id: focusedDhikrId) {
                            await scrollToFocusedDhikr(scrollProxy, isTwoColumn: isTwoColumn)
                        }
                    }

                    if let jump = jumpTargetInfo {
                        AdhkarJumpPillView(direction: jump.direction, isPlaying: jump.isPlaying, engine: engine) {
                            guard let target = scrollTarget(for: jump.dhikrId, isTwoColumn: isTwoColumn) else { return }
                            withAnimation(.easeInOut(duration: 0.30)) {
                                scrollProxy.scrollTo(target, anchor: .top)
                            }
                        }
                        .padding(.top, BayaanScale.ms(8))
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: BayaanScale.ms(2)) {
                    Text(AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    Text(
                        AdhkarMetadataLookup.tPlural(
                            engine,
                            "home:adhkar.count",
                            count: Int64(savedItems.count),
                            fallback: language == .ar
                                ? (savedItems.count == 1 ? "ذكر واحد" : (savedItems.count == 2 ? "ذكران" : "\(savedItems.count) أذكار"))
                                : "\(savedItems.count) adhkar"
                        )
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                }
            }
        }
        .navigationDestination(item: $selectedReaderIndex) { idx in
            DhikrReaderPagerScreen(
                listId: "saved",
                listTitle: AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved"),
                superCategory: nil,
                items: savedItems,
                initialIndex: idx,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                settings: settings,
                coordinator: coordinator,
                onSavedChanged: {
                    reloadSavedItems()
                }
            )
        }
        .onAppear {
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
            reloadSavedItems()
            if !hasAutoOpenedInitial,
               let targetId = initialDhikrId,
               let idx = savedItems.firstIndex(where: { $0.id == targetId })
            {
                hasAutoOpenedInitial = true
                if openReader {
                    selectedReaderIndex = idx
                } else if idx > 0 {
                    focusedDhikrId = targetId
                }
            }
        }
        .onChange(of: language) { _, next in
            settings.applyLanguage(next)
        }
        .onChange(of: collectionStore.savedAdhkarIds) { _, _ in
            reloadSavedItems()
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("saved_adhkar_list")
    }

    private func scrollTarget(for dhikrId: String, isTwoColumn: Bool) -> String? {
        AdhkarListRows.scrollTarget(dhikrId: dhikrId, sections: [savedItems.map(\.id)], isTwoColumn: isTwoColumn)
    }

    /// Puts the dhikr of a `?dhikr=` link at the top of the list.
    private func scrollToFocusedDhikr(_ proxy: ScrollViewProxy, isTwoColumn: Bool) async {
        guard let dhikrId = focusedDhikrId,
              let target = scrollTarget(for: dhikrId, isTwoColumn: isTwoColumn)
        else { return }
        // The rows exist after this update. The second pass corrects the first, which used
        // estimated heights for the rows above.
        await Task.yield()
        proxy.scrollTo(target, anchor: .top)
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled else { return }
        proxy.scrollTo(target, anchor: .top)
        focusedDhikrId = nil
    }

    private func setCardVisible(_ dhikrId: String, _ visible: Bool) {
        guard visibleDhikrIds.contains(dhikrId) != visible else { return }
        if visible {
            visibleDhikrIds.insert(dhikrId)
        } else {
            visibleDhikrIds.remove(dhikrId)
        }
    }

    private func savedCard(entry: (Int, DhikrItem), fillHeight: Bool) -> some View {
        let dhikr = entry.1
        return DhikrListItemCardView(
            dhikr: dhikr,
            indexNumber: entry.0 + 1,
            isCurrent: coordinator.isDhikrCurrent(listId: "saved", dhikrId: dhikr.id),
            isPlaying: coordinator.isDhikrPlaying(listId: "saved", dhikrId: dhikr.id),
            showTranslation: settings.showTranslation,
            fillHeight: fillHeight,
            quranStyle: settings.quranStyle,
            engine: engine
        ) {
            selectedReaderIndex = entry.0
        }
        .id(dhikr.id)
        .modifier(AdhkarCardVisibilityModifier { visible in
            setCardVisible(dhikr.id, visible)
        })
    }

    private func reloadSavedItems() {
        let orderedIds = (try? engine.listFavoriteAdhkarIds()) ?? Array(collectionStore.savedAdhkarIds)
        guard !orderedIds.isEmpty else {
            savedItems = []
            return
        }
        savedItems = (try? engine.getAdhkarByIds(orderedIds)) ?? []
    }
}

// MARK: - Localized Adhkar Sub-Category Short Titles (`content:adhkarShortTitles.*`, 132 keys)

private enum AdhkarLocalizedShortTitle {
    static func localizedTitle(
        rawTitle: String,
        shortTitle: String,
        engine: any BayaanEngineProtocol
    ) -> String {
        let candidates = [
            rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            shortTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
        ]
        for candidate in candidates where !candidate.isEmpty {
            if let key = keyByLowercasedTitle[candidate] {
                let fullKey = "content:adhkarShortTitles.\(key)"
                let translated = engine.translateLocalized(fullKey, localizeDigits: true)
                if !translated.isEmpty && translated != fullKey {
                    return translated
                }
            }
        }
        return shortTitle.isEmpty ? rawTitle : shortTitle
    }

    private static let keyByLowercasedTitle: [String: String] = [
        "a dinner guest's invocation for his host": "forHost",
        "after backbiting": "afterBackbiting",
        "after burial": "afterBurial",
        "after eating": "afterEating",
        "after prayer": "afterPrayer",
        "after rain": "afterRain",
        "after sinning": "afterSinning",
        "after witr": "afterWitr",
        "after wudu": "afterWudu",
        "against bad omens": "againstBadOmens",
        "against dajjal": "againstDajjal",
        "against distraction": "againstDistraction",
        "against enemy": "againstEnemy",
        "against oppression": "againstOppression",
        "against shaytan": "againstShaytan",
        "anger": "anger",
        "anguish": "anguish",
        "animals calling": "animalsCalling",
        "at black stone": "atBlackStone",
        "at muzdalifah": "atMuzdalifah",
        "avoiding evil eye": "avoidingEvilEye",
        "bad dreams": "badDreams",
        "before eating": "beforeEating",
        "before intimacy": "beforeIntimacy",
        "before salam": "beforeSalam",
        "before sleep": "beforeSleep",
        "before wudu": "beforeWudu",
        "being praised": "beingPraised",
        "between corners": "betweenCorners",
        "between prostrations": "betweenProstrations",
        "breaking fast": "breakingFast",
        "child janazah": "childJanazah",
        "closing eyes": "closingEyes",
        "community etiquette": "communityEtiquette",
        "complimenting clothes": "complimentingClothes",
        "condolences": "condolences",
        "congratulations for new parents and how they should respond": "newParents",
        "day of arafat": "dayOfArafat",
        "declining food": "decliningFood",
        "difficulty": "difficulty",
        "disappointment": "disappointment",
        "dog barking": "dogBarking",
        "doubt in faith": "doubtInFaith",
        "drought": "drought",
        "during journey": "duringJourney",
        "during ruku": "duringRuku",
        "during sujood": "duringSujood",
        "entering home": "enteringHome",
        "entering market": "enteringMarket",
        "entering mosque": "enteringMosque",
        "entering restroom": "enteringRestroom",
        "entering town": "enteringTown",
        "excellence of dhikr": "excellenceOfDhikr",
        "excellence of salawat": "excellenceOfSalawat",
        "fear": "fear",
        "fear of harm": "fearOfHarm",
        "fear of shirk": "fearOfShirk",
        "fear of sleep": "fearOfSleep",
        "first fruits": "firstFruits",
        "foiling shaytan": "foilingShaytan",
        "for dying person": "forDyingPerson",
        "for groom": "forGroom",
        "for host": "forHost",
        "for traveler": "forTraveler",
        "getting dressed": "gettingDressed",
        "giving salam": "givingSalam",
        "glorifying allah": "glorifyingAllah",
        "glorifying and magnifying allah on the journey": "duringJourney",
        "going to mosque": "goingToMosque",
        "good news": "goodNews",
        "good or bad news": "goodOrBadNews",
        "hearing adhan": "hearingAdhan",
        "how a muslim should praise another muslim": "praisingOthers",
        "how the prophet glorified allah": "glorifyingAllah",
        "how to recite blessings on the prophet after the tashahhud": "salawatInPrayer",
        "how to reply to a disbeliever if he says salam to you": "respondingToSalam",
        "how to seek allah's protection for children": "protectingChildren",
        "iftar invitation": "iftarInvitation",
        "in gatherings": "inGatherings",
        "invocation (upon receipt of the loan) for someone who lends you money": "receivingLoan",
        "invocation against an enemy": "againstEnemy",
        "invocation against evil portent": "againstBadOmens",
        "invocation against the distractions of satan during the prayer and recitation of the quran": "againstDistraction",
        "invocation for a family who invites you to break your fast with them": "iftarInvitation",
        "invocation for a layover (stopping along the way) on the journey": "travelStop",
        "invocation for allah's protection from the false messiah": "againstDajjal",
        "invocation for anger": "anger",
        "invocation for at-tashahhud (sitting in prayer)": "tashahhud",
        "invocation for closing the eyes of the dead": "closingEyes",
        "invocation for entering a market": "enteringMarket",
        "invocation for entering a town or city": "enteringTown",
        "invocation for entering the mosque": "enteringMosque",
        "invocation for entering the restroom": "enteringRestroom",
        "invocation for fear of shirk": "fearOfShirk",
        "invocation for going to the mosque": "goingToMosque",
        "invocation for leaving the mosque": "leavingMosque",
        "invocation for leaving the restroom": "leavingRestroom",
        "invocation for riding in a vehicle or on an animal": "ridingVehicle",
        "invocation for sighting the new moon": "newMoon",
        "invocation for sneezing": "sneezing",
        "invocation for someone who does good to you": "thankingOthers",
        "invocation for someone who gives you drink or offers it to you": "offeredDrink",
        "invocation for someone who offers you a share of his wealth": "offeredWealth",
        "invocation for someone who offers you food when you are fasting, which you decline": "decliningFood",
        "invocation for someone who says: may allah forgive you": "receivingForgiveness",
        "invocation for someone who tells you i love you for the sake of allah": "loveForAllah",
        "invocation for someone who tells you: may allah bless you": "receivingBlessing",
        "invocation for someone you have spoken ill to": "afterBackbiting",
        "invocation for the bereaved": "condolences",
        "invocation for the groom": "forGroom",
        "invocation for the withholding of the rain": "drought",
        "invocation for traveling": "startingTravel",
        "invocation for visiting the graves": "visitingGraves",
        "invocation for when it rains": "whenRaining",
        "invocation for when it thunder": "thunder",
        "invocation for when something you dislike happens, or for when you fail to achieve what you attempt to do": "disappointment",
        "invocation for when tragedy strikes": "tragedy",
        "invocation for when you find something becoming difficult for you": "difficulty",
        "invocation for when you see the first dates of the season": "firstFruits",
        "invocation for when your vehicle or mount begins to fail": "vehicleTrouble",
        "invocation to be recited after burying the dead": "afterBurial",
        "invocation to be recited before intercourse": "beforeIntimacy",
        "invocation to be recited between the yemenite corner and the black stone": "betweenCorners",
        "invocation to be recited on the day of arafat": "dayOfArafat",
        "invocation to be recited when placing the dead in his grave": "placingInGrave",
        "invocation to be recited while standing at safa and marwah": "safaAndMarwah",
        "invocation to say if you stir in the night": "stirringAtNight",
        "invocation upon hearing a dog barking in the night": "dogBarking",
        "invocation upon hearing the cock's crow or the bray of a donkey": "animalsCalling",
        "invocation when getting dressed": "gettingDressed",
        "invocation when putting on new clothes": "newClothes",
        "invocations after eating": "afterEating",
        "invocations after the final tash-ahhud and before ending the prayer": "beforeSalam",
        "invocations against the devil and his promptings": "againstShaytan",
        "invocations against the oppression of rulers": "againstOppression",
        "invocations before eating": "beforeEating",
        "invocations during ruki' (bowing in prayer)": "duringRuku",
        "invocations during sujood": "duringSujood",
        "invocations for a child in the funeral prayer": "childJanazah",
        "invocations for anguish": "anguish",
        "invocations for breaking the fast": "breakingFast",
        "invocations for if you are stricken by in your faith": "doubtInFaith",
        "invocations for qunut in the witr prayer": "qunut",
        "invocations for rising from the ruki'": "risingFromRuku",
        "invocations for sitting between two prostrations": "betweenProstrations",
        "invocations for someone who has put on new clothes": "complimentingClothes",
        "invocations for the beginning of the prayer": "openingPrayer",
        "invocations for the dead in the funeral prayer": "janazahPrayer",
        "invocations for the setting of a debt": "settlingDebt",
        "invocations for visiting the sick": "visitingSick",
        "invocations for when the wind blows": "windBlowing",
        "invocations for when you meet an adversary or a powerful ruler.": "meetingAdversary",
        "invocations in times of worry and grief": "worryAndGrief",
        "invocations of the terminal ill": "terminalIllness",
        "istighfar": "istighfar",
        "istikharah": "istikharah",
        "istikharah (seeking allah's counsel)": "istikharah",
        "janazah prayer": "janazahPrayer",
        "leaving behind": "leavingBehind",
        "leaving gathering": "leavingGathering",
        "leaving home": "leavingHome",
        "leaving mosque": "leavingMosque",
        "leaving restroom": "leavingRestroom",
        "love for allah": "loveForAllah",
        "meeting adversary": "meetingAdversary",
        "morning & evening": "morningAndEvening",
        "new clothes": "newClothes",
        "new moon": "newMoon",
        "new parents": "newParents",
        "offered drink": "offeredDrink",
        "offered wealth": "offeredWealth",
        "opening prayer": "openingPrayer",
        "others sneezing": "othersSneezing",
        "pain": "pain",
        "placing in grave": "placingInGrave",
        "praising others": "praisingOthers",
        "protecting children": "protectingChildren",
        "qunut": "qunut",
        "receiving blessing": "receivingBlessing",
        "receiving forgiveness": "receivingForgiveness",
        "receiving loan": "receivingLoan",
        "repentance and seeking forgiveness": "istighfar",
        "responding to salam": "respondingToSalam",
        "returning home": "returningHome",
        "reward of visiting": "rewardOfVisiting",
        "riding vehicle": "ridingVehicle",
        "rising from ruku": "risingFromRuku",
        "rudeness while fasting": "rudenessWhileFasting",
        "safa & marwah": "safaAndMarwah",
        "salawat in prayer": "salawatInPrayer",
        "saying allahu akbar when passing the black stone": "atBlackStone",
        "saying allahu akbar while stoning the three pillars at mina": "stoningJamarat",
        "seeing misfortune": "seeingMisfortune",
        "seeking rain": "seekingRain",
        "settling debt": "settlingDebt",
        "slaughtering": "slaughtering",
        "sneezing": "sneezing",
        "some invocations for rain": "seekingRain",
        "spreading the greetings of salam (peace)": "givingSalam",
        "starting travel": "startingTravel",
        "stirring at night": "stirringAtNight",
        "stoning jamarat": "stoningJamarat",
        "sujood tilawah": "sujoodTilawah",
        "supplication after it rains": "afterRain",
        "supplication to be recited at the sacred area of muzdalifah": "atMuzdalifah",
        "supplications for prostrating due to recitation of the qur'an": "sujoodTilawah",
        "supplications for when you wake up": "wakingUp",
        "surprise": "surprise",
        "talbiyah": "talbiyah",
        "tashahhud": "tashahhud",
        "terminal illness": "terminalIllness",
        "thanking others": "thankingOthers",
        "the excellence of asking for allah's blessings upon the prophet pbuh": "excellenceOfSalawat",
        "the excellence of remembering allah": "excellenceOfDhikr",
        "the expiation of assembly - kaffaratul-majlis": "leavingGathering",
        "the groom's supplication on the wedding night or when buying an animal": "weddingNight",
        "the pilgrim's announcement of his arrival for hajj or umrah": "talbiyah",
        "the resident's invocations for the traveler": "forTraveler",
        "the reward for visiting the sick": "rewardOfVisiting",
        "the traveler's invocation at dawn": "travelerAtDawn",
        "the traveler's invocation for the one he leaves behind": "leavingBehind",
        "thunder": "thunder",
        "tragedy": "tragedy",
        "travel stop": "travelStop",
        "traveler at dawn": "travelerAtDawn",
        "types of goodness and good etiquette for community life": "communityEtiquette",
        "undressing": "undressing",
        "vehicle trouble": "vehicleTrouble",
        "visiting graves": "visitingGraves",
        "visiting sick": "visitingSick",
        "waking up": "wakingUp",
        "wedding night": "weddingNight",
        "what a muslim should say when he is praised": "beingPraised",
        "what to do if you have a bad dream or nightmare": "badDreams",
        "what to encourage the dying person to say": "forDyingPerson",
        "what to say after completing the prayer": "afterPrayer",
        "what to say and do if you commit a sin": "afterSinning",
        "what to say before performing ablution": "beforeWudu",
        "what to say before sleeping": "beforeSleep",
        "what to say if something happens to please you or to displease you": "goodOrBadNews",
        "what to say if you are afraid to go to sleep or feel lonely and depressed": "fearOfSleep",
        "what to say if you fear people may harm you": "fearOfHarm",
        "what to say if you see someone afflicted by misfortune": "seeingMisfortune",
        "what to say immediately following the witr prayer": "afterWitr",
        "what to say to foil the devil's plots": "foilingShaytan",
        "what to say to the disbeliever if he sneezes and praises allah": "othersSneezing",
        "what to say upon completing ablution": "afterWudu",
        "what to say upon hearing the athan (call to prayer)": "hearingAdhan",
        "what to say upon returning from a journey": "returningHome",
        "what to say when entering the home": "enteringHome",
        "what to say when leaving the home": "leavingHome",
        "what to say when slaughtering or sacrificing an animal": "slaughtering",
        "what to say when something that pleases you happens": "goodNews",
        "what to say when surprised or startled": "surprise",
        "what to say when undressing": "undressing",
        "what to say when you are fasting and someone is rude to you": "rudenessWhileFasting",
        "what to say when you fear you may afflict something with the evil eye": "avoidingEvilEye",
        "what to say when you feel a pain in your body": "pain",
        "what to say when you feel frightened": "fear",
        "what to say while sitting in an assembly": "inGatherings",
        "when raining": "whenRaining",
        "wind blowing": "windBlowing",
        "words of remembrance for morning and evening": "morningAndEvening",
        "worry & grief": "worryAndGrief",
    ]
}
