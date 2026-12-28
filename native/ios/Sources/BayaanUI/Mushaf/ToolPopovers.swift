import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - iPad Native Ambient Popover (`380pt` Width, Stops Sampling on Dismiss)

/// Native iPad popover for Ambient Sounds matching `origin/develop/components/popovers/ToolPopovers.tsx`:
/// - On iPad (`horizontalSizeClass == .regular`): presents a native `.popover` at **`380pt` width**,
///   automatically stopping ambient sampling when dismissed while main Quran playback is idle.
/// - On iPhone (`horizontalSizeClass != .regular`): invokes `onFallbackPress` to present a sheet.
public struct AmbientPopover<TriggerLabel: View>: View {
    public static var popoverWidth: CGFloat { 380 }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var mixer: AmbientSoundsMixer
    public let themeSpec: MushafReadingThemeSpec
    public let isMainAudioPlaying: Bool
    public let onFallbackPress: () -> Void
    public let onDismiss: (() -> Void)?
    public let engine: (any BayaanEngineProtocol)?
    private let label: () -> TriggerLabel

    @State private var isPresented: Bool = false

    public init(
        mixer: AmbientSoundsMixer,
        themeSpec: MushafReadingThemeSpec,
        isMainAudioPlaying: Bool,
        onFallbackPress: @escaping () -> Void,
        onDismiss: (() -> Void)? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.mixer = mixer
        self.themeSpec = themeSpec
        self.isMainAudioPlaying = isMainAudioPlaying
        self.onFallbackPress = onFallbackPress
        self.onDismiss = onDismiss
        self.engine = engine
        self.label = label
    }

    private var usesNativePopover: Bool {
        #if os(iOS)
        return horizontalSizeClass == .regular
        #else
        return true
        #endif
    }

    public var body: some View {
        Button {
            if usesNativePopover {
                isPresented.toggle()
            } else {
                onFallbackPress()
            }
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            AmbientSoundsPopoverContentView(
                mixer: mixer,
                themeSpec: themeSpec,
                onClose: { isPresented = false },
                engine: engine
            )
            .environment(\.bayaanLanguage, language)
            .frame(width: Self.popoverWidth)
            .background(themeSpec.background)
            .presentationCompactAdaptation(.popover)
            .onDisappear {
                mixer.stopSamplingIfMainIdle(isMainActivelyPlaying: isMainAudioPlaying)
                onDismiss?()
            }
        }
        .onChange(of: isPresented) { wasOpen, nowOpen in
            if wasOpen && !nowOpen {
                mixer.stopSamplingIfMainIdle(isMainActivelyPlaying: isMainAudioPlaying)
                onDismiss?()
            }
        }
    }
}

/// Interactive 7-track ambient soundscape panel hosted inside `AmbientPopover` (380pt) or iPhone sheet.
public struct AmbientSoundsPopoverContentView: View {
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var mixer: AmbientSoundsMixer
    public let themeSpec: MushafReadingThemeSpec
    public let onClose: (() -> Void)?
    public let engine: (any BayaanEngineProtocol)?

    public init(
        mixer: AmbientSoundsMixer,
        themeSpec: MushafReadingThemeSpec,
        onClose: (() -> Void)? = nil,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.mixer = mixer
        self.themeSpec = themeSpec
        self.onClose = onClose
        self.engine = engine
    }

    /// RN scales the panel on a phone and writes plain points on a tablet (`AmbientSoundsPanel.tsx`).
    private func scaled(_ size: CGFloat) -> CGFloat {
        BayaanScale.isTablet ? size : BayaanScale.ms(size)
    }

    private var activeLanguage: LanguageCode {
        engine?.currentLanguage() ?? language
    }

    private var isRTL: Bool {
        engine?.isLanguageRTL(activeLanguage) ?? activeLanguage.isRTL
    }

    private var headerTracking: CGFloat {
        isRTL ? 0 : 0.9
    }

    private func t(
        _ key: String,
        params: [TranslationParam] = [],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        if let engine {
            let val = params.isEmpty
                ? engine.translateLocalized(key, localizeDigits: true)
                : engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
            if !val.isEmpty && val != key {
                return val
            }
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func localizedPercent(_ volume: Float) -> String {
        let pct = Int((volume * 100).rounded())
        let digits = MushafMetadata.localizedDigits(pct, language: activeLanguage)
        return t(
            "sheets:percent",
            params: [TranslationParam(key: "value", value: "\(pct)")],
            fallbackEn: "\(pct)%",
            fallbackAr: "\(digits)٪"
        )
    }

    private func localizedTrackName(_ track: AmbientSoundTrack) -> String {
        let fallbackAr: String
        switch track {
        case .rain: fallbackAr = "مطر"
        case .forest: fallbackAr = "غابة"
        case .ocean: fallbackAr = "محيط"
        case .stream: fallbackAr = "جدول ماء"
        case .thunder: fallbackAr = "رعد"
        case .fireplace: fallbackAr = "موقد"
        case .wind: fallbackAr = "رياح"
        }
        return t(
            "sheets:ambient.sounds.\(track.rawValue)",
            fallbackEn: track.displayName,
            fallbackAr: fallbackAr
        )
    }

    private func localizedPresetName(_ preset: AmbientPreset) -> String {
        guard isRTL else { return preset.name }
        switch preset.id {
        case "night-rain": return "مطر ليلي"
        case "forest-stream": return "جدول الغابة"
        case "ocean-calm": return "هدوء المحيط"
        case "warm-hearth": return "موقد دافئ"
        default: return preset.name
        }
    }

    public var body: some View {
        let masterToggle = Binding<Bool>(
            get: { mixer.isMasterEnabled },
            set: { isOn in
                let sound = mixer.preferredTrack
                mixer.setMasterEnabled(isOn)
                BayaanAnalytics.track(.ambientToggled(soundType: (sound ?? mixer.preferredTrack)?.rawValue, enabled: isOn))
            }
        )
        let masterVol = Binding<Double>(
            get: { Double(mixer.masterVolume) },
            set: { mixer.setMasterVolume(Float($0)) }
        )
        let titleText = t("sheets:ambient.title", fallbackEn: "Ambient Sounds", fallbackAr: "الأصوات المحيطة")
        let subtitleText = isRTL
            ? "أضف أصواتًا طبيعية هادئة في خلفية التلاوة"
            : "Layer calming nature soundscapes behind recitation"
        let volumeHeaderText = isRTL
            ? "\(t("sheets:ambient.volume", fallbackEn: "Volume", fallbackAr: "مستوى الصوت")) الرئيسي"
            : "MASTER VOLUME"
        let presetsHeaderText = isRTL ? "إعدادات مسبقة" : "PRESETS"
        let stopAllText = isRTL ? "إيقاف جميع الأصوات المحيطة" : "Stop All Ambient Sounds"

        ScrollView {
            VStack(alignment: .leading, spacing: scaled(14)) {
                HStack {
                    VStack(alignment: .leading, spacing: scaled(2)) {
                        Text(titleText)
                            .font(BayaanFont.ui(size: scaled(16), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(themeSpec.text)
                        Text(subtitleText)
                            .font(BayaanFont.ui(size: scaled(11.5), weight: .regular, language: activeLanguage))
                            .foregroundStyle(themeSpec.textSecondary.opacity(0.8))
                    }
                    Spacer()
                    Toggle("", isOn: masterToggle)
                        .labelsHidden()
                        .tint(themeSpec.accent)
                        .accessibilityLabel(titleText)
                }

                // Master volume
                VStack(alignment: .leading, spacing: scaled(4)) {
                    HStack {
                        Text(volumeHeaderText)
                            .font(BayaanFont.ui(size: scaled(10.5), weight: .semibold, language: activeLanguage))
                            .tracking(headerTracking)
                            .foregroundStyle(themeSpec.sectionLabelColor)
                        Spacer()
                        Text(localizedPercent(mixer.masterVolume))
                            .font(BayaanFont.ui(size: scaled(11), weight: .bold, language: activeLanguage))
                            .foregroundStyle(themeSpec.accent)
                    }
                    Slider(value: masterVol, in: 0...1)
                        .tint(themeSpec.accent)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .padding(scaled(12))
                .background(themeSpec.sheetCardBackground, in: RoundedRectangle(cornerRadius: scaled(14), style: .continuous))

                // Presets
                VStack(alignment: .leading, spacing: scaled(6)) {
                    Text(presetsHeaderText)
                        .font(BayaanFont.ui(size: scaled(10.5), weight: .semibold, language: activeLanguage))
                        .tracking(headerTracking)
                        .foregroundStyle(themeSpec.sectionLabelColor)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: scaled(8)) {
                            ForEach(AmbientPreset.allPresets) { preset in
                                let active = mixer.activePresetId == preset.id
                                Button {
                                    mixer.applyPreset(preset)
                                } label: {
                                    Text(localizedPresetName(preset))
                                        .font(BayaanFont.ui(size: scaled(12), weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(active ? themeSpec.background : themeSpec.text)
                                        .padding(.horizontal, scaled(12))
                                        .padding(.vertical, scaled(7))
                                        .background(
                                            active ? themeSpec.accent : themeSpec.pillBackground,
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // 7 Independent Tracks
                VStack(spacing: scaled(8)) {
                    ForEach(AmbientSoundTrack.allCases) { track in
                        let ch = mixer.channel(for: track)
                        let volBinding = Binding<Double>(
                            get: { Double(ch.volume) },
                            set: { mixer.setTrackVolume(track, volume: Float($0)) }
                        )
                        VStack(spacing: scaled(4)) {
                            HStack {
                                Button {
                                    mixer.toggleTrack(track)
                                } label: {
                                    HStack(spacing: scaled(8)) {
                                        Image(systemName: iconName(for: track))
                                            .font(.system(size: scaled(14)))
                                            .foregroundStyle(ch.isEnabled ? themeSpec.accent : themeSpec.textSecondary)
                                            .frame(width: scaled(22))
                                        Text(localizedTrackName(track))
                                            .font(BayaanFont.ui(size: scaled(13.5), weight: .medium, language: activeLanguage))
                                            .foregroundStyle(themeSpec.text)
                                    }
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                if ch.isEnabled {
                                    Text(localizedPercent(ch.volume))
                                        .font(BayaanFont.ui(size: scaled(11), weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(themeSpec.textSecondary)
                                }
                            }
                            if ch.isEnabled {
                                Slider(value: volBinding, in: 0...1)
                                    .tint(themeSpec.accent)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        .padding(.horizontal, scaled(12))
                        .padding(.vertical, scaled(8))
                        .background(themeSpec.sheetCardBackground, in: RoundedRectangle(cornerRadius: scaled(12), style: .continuous))
                    }
                }

                if mixer.isMasterEnabled {
                    Button {
                        BayaanAnalytics.track(.ambientToggled(soundType: mixer.preferredTrack?.rawValue, enabled: false))
                        mixer.stopAll()
                    } label: {
                        Text(stopAllText)
                            .font(BayaanFont.ui(size: scaled(13), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(themeSpec.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, scaled(9))
                            .background(themeSpec.pillBackground, in: RoundedRectangle(cornerRadius: scaled(10), style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(scaled(16))
        }
        .frame(maxHeight: 500)
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }

    private func iconName(for track: AmbientSoundTrack) -> String {
        switch track {
        case .rain: return "cloud.rain.fill"
        case .forest: return "leaf.fill"
        case .ocean: return "water.waves"
        case .stream: return "drop.fill"
        case .thunder: return "cloud.bolt.fill"
        case .fireplace: return "flame.fill"
        case .wind: return "wind"
        }
    }
}

// MARK: - iPad Native Reading Settings Popover (`400pt` Width x `70%` Height)

/// Native iPad popover for Reading Settings (`Aa` / settings gear) matching
/// `origin/develop/components/popovers/ToolPopovers.tsx`:
/// - On iPad (`horizontalSizeClass == .regular`): presents a native `.popover` at **`400pt` width**
///   and **`70%` window height** hosting `MushafSettingsSheetView`.
/// - On iPhone, also a large one in landscape, and in a narrow iPad window: invokes `onFallbackPress` to
///   present a `.sheet` (`useNativePopover.ts`).
public struct ReadingSettingsPopover<TriggerLabel: View>: View {
    public static var popoverWidth: CGFloat { 400 }
    public static var popoverHeightFraction: CGFloat { 0.70 }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @Bindable public var store: MushafReaderStore
    public let hifzController: IosRecitationController?
    public let onOpenRecitationModels: (() -> Void)?
    public let onSyncThemeMode: ((BayaanThemeMode) -> Void)?
    public let onSyncReadingTheme: ((BayaanReadingTheme) -> Void)?
    public let onFallbackPress: () -> Void
    private let label: () -> TriggerLabel

    @State private var isPresented: Bool = false

    public init(
        store: MushafReaderStore,
        hifzController: IosRecitationController? = nil,
        onOpenRecitationModels: (() -> Void)? = nil,
        onSyncThemeMode: ((BayaanThemeMode) -> Void)? = nil,
        onSyncReadingTheme: ((BayaanReadingTheme) -> Void)? = nil,
        onFallbackPress: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.store = store
        self.hifzController = hifzController
        self.onOpenRecitationModels = onOpenRecitationModels
        self.onSyncThemeMode = onSyncThemeMode
        self.onSyncReadingTheme = onSyncReadingTheme
        self.onFallbackPress = onFallbackPress
        self.label = label
    }

    private var usesNativePopover: Bool {
        #if os(iOS)
        return BayaanScale.isTablet && horizontalSizeClass == .regular
        #else
        return true
        #endif
    }

    /// 70% of the window and at least 480pt, but never taller than the window has room for.
    static func popoverHeight(windowHeight: CGFloat) -> CGFloat {
        let preferred = max(480, (windowHeight * popoverHeightFraction).rounded())
        return min(preferred, max(0, windowHeight - 100))
    }

    public static func resolvedPopoverHeight() -> CGFloat {
        #if os(iOS)
        let windowHeight: CGFloat = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: \.isKeyWindow)?.bounds.height
            ?? UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.screen.bounds.height }
                .first
            ?? 1024
        return popoverHeight(windowHeight: windowHeight)
        #else
        return 640
        #endif
    }

    public var body: some View {
        Button {
            if usesNativePopover {
                isPresented.toggle()
            } else {
                onFallbackPress()
            }
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            let lang = store.language
            let rtl = store.engine.isLanguageRTL(lang)
            MushafSettingsSheetView(
                store: store,
                hifzController: hifzController,
                onOpenRecitationModels: onOpenRecitationModels.map { openHandler in
                    {
                        isPresented = false
                        openHandler()
                    }
                },
                onSyncThemeMode: onSyncThemeMode,
                showDragIndicator: false,
                onSyncReadingTheme: onSyncReadingTheme
            )
            .environment(\.bayaanLanguage, lang)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .frame(width: Self.popoverWidth, height: Self.resolvedPopoverHeight())
            .presentationCompactAdaptation(.popover)
            // Colours the arrow as well, which the card does not; on iOS 17 the card sets no colour for it.
            .presentationBackground(store.themeSpec.chrome.background)
        }
    }
}
