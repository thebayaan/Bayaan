import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

private let mushafAudioSpeeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

// MARK: - iOS 26 Liquid Glass Surface Helper (`main.tsx:1001-1008`, `app/mushaf.tsx:313-533`)

internal struct MushafLiquidGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let isDark: Bool
    let tintColor: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tintColor {
                if interactive {
                    content.glassEffect(.regular.tint(tintColor).interactive(), in: shape)
                } else {
                    content.glassEffect(.regular.tint(tintColor), in: shape)
                }
            } else {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: shape)
                } else {
                    content.glassEffect(.regular, in: shape)
                }
            }
        } else {
            fallbackSurface(content)
        }
        #else
        fallbackSurface(content)
        #endif
    }

    @ViewBuilder
    private func fallbackSurface(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tintColor {
                        shape.fill(tintColor)
                    } else {
                        shape.fill(isDark ? Color.black.opacity(0.30) : Color.white.opacity(0.45))
                    }
                }
            }
            .overlay(
                shape.stroke(
                    isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.08),
                    lineWidth: 0.75
                )
            )
            .shadow(color: Color.black.opacity(isDark ? 0.30 : 0.08), radius: 10, x: 0, y: 3)
    }
}

internal extension View {
    func mushafLiquidGlass<S: Shape>(
        in shape: S,
        isDark: Bool,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(MushafLiquidGlassModifier(shape: shape, isDark: isDark, tintColor: tint, interactive: interactive))
    }
}

// MARK: - Top Floating Header Overlay

/// Floating iOS 26 Liquid Glass Mushaf header matching `origin/develop` `components/mushaf/main.tsx:988-1106`:
/// `[Back Circle]` — strictly screen-centered `[SurahName ▾ / Page N · Juz J · Rewayah]` — `[Share | Settings]` capsule
/// rendered over a transparent backdrop (no opaque bar or divider).
public struct MushafFloatingHeaderView: View {
    @Environment(\.bayaanLanguage) private var envLanguage

    public let surahTitle: String
    public let currentPage: UInt16
    public let juzNumber: UInt8
    public let rewayahLabel: String
    public let readingMode: MushafReadingMode
    public let themeSpec: MushafReadingThemeSpec
    public let store: MushafReaderStore?
    public let ambientMixer: AmbientSoundsMixer?
    public let isMainAudioPlaying: Bool
    public let onSyncThemeMode: ((BayaanThemeMode) -> Void)?
    public let onOpenAmbientSheet: (() -> Void)?
    public let onNavigateBack: (() -> Void)?
    public let onOpenQuickJump: () -> Void
    public let onCycleReadingMode: () -> Void
    public let onOpenSettings: () -> Void
    public let onShare: (() -> Void)?
    public let hifzController: IosRecitationController?
    public let onOpenRecitationModels: (() -> Void)?
    public let onSyncReadingTheme: ((BayaanReadingTheme) -> Void)?

    public init(
        surahTitle: String,
        currentPage: UInt16,
        juzNumber: UInt8,
        rewayahLabel: String,
        readingMode: MushafReadingMode,
        themeSpec: MushafReadingThemeSpec,
        store: MushafReaderStore? = nil,
        ambientMixer: AmbientSoundsMixer? = nil,
        isMainAudioPlaying: Bool = false,
        onSyncThemeMode: ((BayaanThemeMode) -> Void)? = nil,
        onOpenAmbientSheet: (() -> Void)? = nil,
        onNavigateBack: (() -> Void)?,
        onOpenQuickJump: @escaping () -> Void,
        onCycleReadingMode: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onShare: (() -> Void)? = nil,
        hifzController: IosRecitationController? = nil,
        onOpenRecitationModels: (() -> Void)? = nil,
        onSyncReadingTheme: ((BayaanReadingTheme) -> Void)? = nil
    ) {
        self.surahTitle = surahTitle
        self.currentPage = currentPage
        self.juzNumber = juzNumber
        self.rewayahLabel = rewayahLabel
        self.readingMode = readingMode
        self.themeSpec = themeSpec
        self.store = store
        self.ambientMixer = ambientMixer
        self.isMainAudioPlaying = isMainAudioPlaying
        self.onSyncThemeMode = onSyncThemeMode
        self.onOpenAmbientSheet = onOpenAmbientSheet
        self.onNavigateBack = onNavigateBack
        self.onOpenQuickJump = onOpenQuickJump
        self.onCycleReadingMode = onCycleReadingMode
        self.onOpenSettings = onOpenSettings
        self.onShare = onShare
        self.hifzController = hifzController
        self.onOpenRecitationModels = onOpenRecitationModels
        self.onSyncReadingTheme = onSyncReadingTheme
    }

    private var activeLanguage: LanguageCode {
        envLanguage == .en ? (store?.language ?? .en) : envLanguage
    }

    private var isRTL: Bool {
        store?.engine.isLanguageRTL(activeLanguage) ?? activeLanguage.isRTL
    }

    private func t(
        _ key: String,
        params: [TranslationParam] = [],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        if let engine = store?.engine {
            let val = params.isEmpty
                ? engine.translateLocalized(key, localizeDigits: true)
                : engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
            if !val.isEmpty && val != key {
                return val
            }
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    /// Resolves `pageToSurah[currentPage]` (`mushafLayout.ts:53-66`), ensuring multi-surah pages like
    /// Page 604 display `An-Nas` / `الناس` rather than the first surah on the page.
    private var resolvedSurahTitle: String {
        if let store, !store.surahs.isEmpty,
           let primary = MushafMetadata.primarySurahForPage(
               currentPage,
               surahs: store.surahs,
               script: store.script
           ) {
            let preferred = isRTL ? primary.nameArabic : primary.name
            if !preferred.isEmpty { return preferred }
            return primary.name
        }
        return surahTitle
    }

    private var resolvedRewayahLabel: String {
        if let store {
            return store.localizedShortRewayahLabel(store.rewayah)
        }
        guard isRTL else { return rewayahLabel }
        switch rewayahLabel.lowercased() {
        case "hafs": return "حفص"
        case "warsh": return "ورش"
        case "qalun": return "قالون"
        case "shu'bah", "shubah": return "شعبة"
        case "al-duri", "duri": return "الدوري (أبو عمرو)"
        case "al-susi", "susi": return "السوسي"
        case "al-bazzi", "bazzi": return "البزي"
        case "qunbul": return "قنبل"
        default: return rewayahLabel
        }
    }

    private var headerMetaText: String {
        let pageDigits = MushafMetadata.localizedDigits(Int(currentPage), language: activeLanguage)
        let juzDigits = MushafMetadata.localizedDigits(Int(juzNumber), language: activeLanguage)
        let rew = resolvedRewayahLabel
        return t(
            "reader:mushaf.headerMeta",
            params: [
                TranslationParam(key: "page", value: "\(currentPage)"),
                TranslationParam(key: "juz", value: "\(juzNumber)"),
                TranslationParam(key: "rewayah", value: rew),
            ],
            fallbackEn: "Page \(currentPage) · Juz \(juzNumber) · \(rew)",
            fallbackAr: "صفحة \(pageDigits) · الجزء \(juzDigits) · \(rew)"
        )
    }

    public var body: some View {
        let pillRadius = BayaanScale.ms(14)
        let titleDarkTint: Color? = themeSpec.isDark ? Color.black.opacity(0.5) : nil
        // Align iPhone top floating glass pills (`topBarInset = 0`) so all 3 pills sit at exact
        // `centerPillY = 171..332` (`back_cy ≈ 84.1pt = 252px @3x`) matching `origin/develop` (`[R4-01]`).
        // On iPad (`safeTop = 24pt`), keep a 5pt top inset below the status bar.
        let topBarInset: CGFloat = BayaanScale.isTablet ? 5 : 0
        // Native iOS 26 light-mode Liquid Glass symbol ink measures `#161915` (`[F-09]`).
        let glassIconInk: Color = themeSpec.isDark ? themeSpec.text : Color(bayaanHex: "#161915")
        let metaText = headerMetaText
        let backLabel = t("common:actions.back", fallbackEn: "Back", fallbackAr: "رجوع")
        let searchLabel = t("common:actions.search", fallbackEn: "Search", fallbackAr: "بحث")
        let searchSurahsHint = t("reader:mushaf.searchSurahs", fallbackEn: "Search surahs", fallbackAr: "البحث في السور")
        let sharePageLabel = t("reader:mushaf.sharePage", fallbackEn: "Share page", fallbackAr: "مشاركة الصفحة")
        let settingsLabel = t("reader:mushaf.settings", fallbackEn: "Mushaf settings", fallbackAr: "إعدادات المصحف")

        ZStack(alignment: .center) {
            // Strictly screen-centered title pill (`main.tsx:1014-1061`), bounded symmetrically so
            // longer Arabic Surah/Rewayah titles NEVER collide with Back or [Share | Settings].
            Button(action: onOpenQuickJump) {
                VStack(spacing: 0) {
                    HStack(spacing: BayaanScale.ms(4)) {
                        Text(resolvedSurahTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(themeSpec.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        BayaanExtendedIconView(
                            .ioniconsChevronDown,
                            size: BayaanScale.ms(14),
                            color: themeSpec.textSecondary
                        )
                    }
                    Text(metaText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                        .foregroundStyle(themeSpec.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.ms(6))
                .contentShape(RoundedRectangle(cornerRadius: pillRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .mushafLiquidGlass(
                in: RoundedRectangle(cornerRadius: pillRadius, style: .continuous),
                isDark: themeSpec.isDark,
                tint: titleDarkTint,
                interactive: false
            )
            .clipShape(RoundedRectangle(cornerRadius: pillRadius, style: .continuous))
            .padding(.horizontal, BayaanScale.ms(90))
            .accessibilityLabel("\(resolvedSurahTitle), \(metaText)")
            .accessibilityHint(searchSurahsHint)

            // Leading back circular glass pill + Trailing 2-icon [Share | Settings] glass capsule
            HStack(spacing: 0) {
                if let onNavigateBack {
                    Button(action: onNavigateBack) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(glassIconInk)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .mushafLiquidGlass(in: Circle(), isDark: themeSpec.isDark)
                    .accessibilityLabel(backLabel)
                } else {
                    Button(action: onOpenQuickJump) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(glassIconInk)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .mushafLiquidGlass(in: Circle(), isDark: themeSpec.isDark)
                    .accessibilityLabel(searchLabel)
                }

                Spacer(minLength: 8)

                // Exact `origin/develop` right capsule (`main.tsx:1064-1105`):
                // Share (Feather `share` @ms(20)) + Settings (Ionicons `options-outline` @ms(22)),
                // gap @ms(20), compact horizontal padding -> exact 88pt (264px @3x) capsule width.
                HStack(spacing: BayaanScale.ms(20)) {
                    Button(action: performShare) {
                        BayaanExtendedIconView(
                            .featherShare,
                            size: BayaanScale.ms(20),
                            color: glassIconInk
                        )
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sharePageLabel)
                    .accessibilityIdentifier("mushaf_header_share")

                    if let store {
                        ReadingSettingsPopover(
                            store: store,
                            hifzController: hifzController,
                            onOpenRecitationModels: onOpenRecitationModels,
                            onSyncThemeMode: onSyncThemeMode,
                            onSyncReadingTheme: onSyncReadingTheme,
                            onFallbackPress: onOpenSettings
                        ) {
                            BayaanExtendedIconView(
                                .ioniconsOptionsOutline,
                                size: BayaanScale.ms(22),
                                color: glassIconInk
                            )
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(settingsLabel)
                    } else {
                        Button(action: onOpenSettings) {
                            BayaanExtendedIconView(
                                .ioniconsOptionsOutline,
                                size: BayaanScale.ms(22),
                                color: glassIconInk
                            )
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(settingsLabel)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(10))
                .frame(height: 44)
                .mushafLiquidGlass(in: Capsule(), isDark: themeSpec.isDark)
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 16)
        .padding(.top, topBarInset)
        .background(Color.clear)
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }

    private func performShare() {
        if let onShare {
            onShare()
            return
        }
        #if os(iOS)
        let appName = isRTL ? "بيان" : "Bayaan"
        let pageDigits = MushafMetadata.localizedDigits(Int(currentPage), language: activeLanguage)
        let summary = t(
            "reader:mushaf.shareMessage",
            params: [
                TranslationParam(key: "page", value: "\(currentPage)"),
                TranslationParam(key: "appName", value: appName),
            ],
            fallbackEn: "Check out page \(currentPage) of the Quran on \(appName)",
            fallbackAr: "اطّلع على الصفحة \(pageDigits) من القرآن الكريم على \(appName)"
        )
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let rootVC = scene.windows.first(where: \.isKeyWindow)?.rootViewController
        else { return }
        var topVC = rootVC
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        let vc = UIActivityViewController(activityItems: [summary], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = topVC.view
        topVC.present(vc, animated: true)
        #endif
    }
}

// MARK: - Floating Toast Banner (`verseUnits.preparing`, Rewayah Fallback, Playback Refusals)

public struct MushafToastBannerView: View {
    @Environment(\.bayaanLanguage) private var language

    public let notice: MushafToastNotice
    public let themeSpec: MushafReadingThemeSpec
    public let onDismiss: () -> Void

    public init(notice: MushafToastNotice, themeSpec: MushafReadingThemeSpec, onDismiss: @escaping () -> Void) {
        self.notice = notice
        self.themeSpec = themeSpec
        self.onDismiss = onDismiss
    }

    private var iconName: String? {
        switch notice.preset {
        case .none: return nil
        case .info: return "info.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch notice.preset {
        case .none: return themeSpec.textSecondary
        case .info: return themeSpec.accent
        case .error: return Color(red: 0.92, green: 0.28, blue: 0.25)
        }
    }

    public var body: some View {
        // Native iOS `burnt` / `SPIndicator` Capsule pill toast (`[F-14]`, matching `AudioNoticeToastBanner`)
        Button(action: onDismiss) {
            HStack(spacing: 10) {
                if let iconName {
                    Image(systemName: iconName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(iconColor)
                }

                VStack(alignment: .center, spacing: 1) {
                    Text(notice.title)
                        .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                        .foregroundStyle(themeSpec.text)
                        .lineLimit(1)
                    if let msg = notice.message, !msg.isEmpty {
                        Text(msg)
                            .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                            .foregroundStyle(themeSpec.textSecondary)
                            .lineLimit(2)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(themeSpec.text.opacity(0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(themeSpec.isDark ? 0.35 : 0.12), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(notice.title)
        .accessibilityHint(language.isRTL ? "اضغط للإغلاق" : "Tap to dismiss")
        .accessibilityIdentifier("mushaf_toast_banner")
    }
}

// MARK: - 3-State Inline Audio Strip (Delegates to `MushafToolbarView`)

public struct MushafInlineAudioStripView: View {
    @Bindable public var store: MushafReaderStore
    public let onOpenQuickJump: () -> Void
    public let onOpenAudioOptions: () -> Void
    public let isRecitationActive: Bool
    public let recitationStatusText: String?
    public let onToggleRecitation: (() -> Void)?
    public let onStopRecitation: (() -> Void)?
    public let onPeekNextWord: (() -> Void)?
    public let onPeekNextAyah: (() -> Void)?

    public init(
        store: MushafReaderStore,
        onOpenQuickJump: @escaping () -> Void,
        onOpenAudioOptions: @escaping () -> Void,
        isRecitationActive: Bool = false,
        recitationStatusText: String? = nil,
        onToggleRecitation: (() -> Void)? = nil,
        onStopRecitation: (() -> Void)? = nil,
        onPeekNextWord: (() -> Void)? = nil,
        onPeekNextAyah: (() -> Void)? = nil
    ) {
        self.store = store
        self.onOpenQuickJump = onOpenQuickJump
        self.onOpenAudioOptions = onOpenAudioOptions
        self.isRecitationActive = isRecitationActive
        self.recitationStatusText = recitationStatusText
        self.onToggleRecitation = onToggleRecitation
        self.onStopRecitation = onStopRecitation
        self.onPeekNextWord = onPeekNextWord
        self.onPeekNextAyah = onPeekNextAyah
    }

    public var body: some View {
        MushafToolbarView(
            store: store,
            isRecitationActive: isRecitationActive,
            recitationStatusText: recitationStatusText,
            onOpenSearch: onOpenQuickJump,
            onOpenOptions: onOpenAudioOptions,
            onToggleRecitation: onToggleRecitation,
            onStopRecitation: onStopRecitation,
            onPeekNextWord: onPeekNextWord,
            onPeekNextAyah: onPeekNextAyah
        )
    }
}

// MARK: - Playback Settings Sheet (`MushafPlayerOptionsSheet.tsx` 1:1)

/// Exact `origin/develop/components/sheets/MushafPlayerOptionsSheet.tsx` port:
/// - Edge-to-edge `BayaanActionSheetContainer`, left-aligned `"Playback Settings"` (`Manrope-Bold @ms(20)`)
/// - Section 1: `"Select Range"` with expandable `"Starting Verse"` & `"Ending Verse"` Surah/Ayah accordions
/// - Section 2: `"Reciter"` navigation row opening inline reciter picker
/// - Section 3: `"Play speed"` 7 full-pill chips (`0.5x`, `0.75x`, `1x`, `1.25x`, `1.5x`, `1.75x`, `2x`)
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanLanguage) private var envLanguage
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Bindable public var store: MushafReaderStore

    private static let reciterPrefKey = MushafReaderStore.reciterPrefKey

    private enum ExpandedAccordion: Equatable {
        case startVerse
        case endVerse
        case reciter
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
    @State private var scrollContentHeight: CGFloat = 0

    public init(store: MushafReaderStore) {
        self.store = store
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

    private func localizedReciterSubtitle(_ reciter: ReciterOptionModel) -> String {
        let catalogRec = try? store.engine.reciter(id: reciter.id)
        let matchedStream = catalogRec?.rewayat.first(where: { $0.id == reciter.rewayahId })
            ?? catalogRec?.rewayat.first

        let rawStyle = matchedStream?.rawStyle ?? reciter.style
        let localizedStyle = M5Formatting.localizedRecitationStyleRaw(
            rawStyle,
            engine: store.engine,
            language: activeLanguage
        )

        let localizedRewayah: String = {
            if let stream = matchedStream {
                return M5Formatting.localizedRewayahName(
                    slug: stream.slug,
                    fallback: stream.displayName,
                    engine: store.engine,
                    language: activeLanguage
                )
            }
            let slug = reciter.rewayahId.lowercased()
            if let rew = RewayahId(rawValue: slug) {
                return store.localizedShortRewayahLabel(rew)
            }
            return M5Formatting.localizedRewayahName(
                slug: reciter.rewayahId,
                fallback: reciter.rewayahId.capitalized,
                engine: store.engine,
                language: activeLanguage
            )
        }()

        return "\(localizedStyle) · \(localizedRewayah)"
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
        let found = store.availableReciters.first(where: { $0.id == selectedReciterId })
        let resolved = store.reciterDisplayName(
            for: selectedReciterId,
            fallbackName: found?.name,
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

    private func windowMetrics() -> (height: CGFloat, topSafe: CGFloat, bottomSafe: CGFloat) {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        let h = keyWindow?.bounds.height ?? scene?.screen.bounds.height ?? 874
        let top = keyWindow?.safeAreaInsets.top ?? 62
        let bot = keyWindow?.safeAreaInsets.bottom ?? 34
        return (h, top, bot)
        #else
        return (874, 0, 0)
        #endif
    }

    public var body: some View {
        let theme = store.themeSpec
        let rowBg = theme.text.opacity(0.06)
        let activeChipBg = theme.text.opacity(0.15)
        // Exact `styles/colorSchemes.ts` `textTertiary` (`#48646b` light / `#888888` dark)
        let tertiaryColor = theme.isDark ? Color(bayaanHex: "#888888") : Color(bayaanHex: "#48646b")
        let metrics = windowMetrics()
        let footerBottomPad = BayaanScale.ms(14)
        let dragHandleHeight = BayaanScale.ms(8) + 14.5
        let footerTotalHeight = 0.5 + BayaanScale.ms(12) + BayaanScale.ms(42) + footerBottomPad
        // `MushafPlayerOptionsSheet.tsx:737` sets `maxHeight: '85%'` inside RN ActionsSheet while
        // native `UISheetPresentationController` owns the bottom safe area below our custom detent.
        let phoneMaxFraction: CGFloat = 0.85
        let effectiveMaxCardHeight: CGFloat = isPad
            ? 760
            : min(metrics.height - metrics.topSafe - metrics.bottomSafe - 16, metrics.height * phoneMaxFraction - metrics.bottomSafe)
        let availableScrollHeight = max(
            180,
            effectiveMaxCardHeight - dragHandleHeight - footerTotalHeight
        )
        let measuredOrEstimated = scrollContentHeight > 0 ? scrollContentHeight : 606
        let cappedScrollHeight = min(measuredOrEstimated, availableScrollHeight)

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
                                value: "\(surahName(for: startSurah)) \(localizedDigits("\(startSurah):\(startAyah)"))",
                                expanded: expandedSection == .startVerse,
                                rowBg: rowBg,
                                theme: theme
                            ) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if expandedSection == .startVerse {
                                        expandedSection = nil
                                    } else {
                                        startPickStep = .surahList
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
                                value: "\(surahName(for: endSurah)) \(localizedDigits("\(endSurah):\(endAyah)"))",
                                expanded: expandedSection == .endVerse,
                                rowBg: rowBg,
                                theme: theme
                            ) {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if expandedSection == .endVerse {
                                        expandedSection = nil
                                    } else {
                                        endPickStep = .surahList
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

                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    expandedSection = (expandedSection == .reciter) ? nil : .reciter
                                }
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
                                    .rotationEffect(.degrees(
                                        expandedSection == .reciter
                                            ? 0
                                            : (isRTL ? 90 : -90)
                                    ))
                                }
                                .padding(.vertical, BayaanScale.ms(14))
                                .padding(.horizontal, BayaanScale.ms(16))
                                .background(rowBg, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, BayaanScale.ms(8))

                            if expandedSection == .reciter {
                                ScrollView(.vertical, showsIndicators: true) {
                                    VStack(spacing: 0) {
                                        ForEach(store.availableReciters) { reciter in
                                            let isSelected = reciter.id == selectedReciterId
                                            Button {
                                                selectedReciterId = reciter.id
                                                store.selectReciter(reciter.id)
                                                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                                                try? store.engine.setPreference(
                                                    key: Self.reciterPrefKey,
                                                    value: reciter.id,
                                                    updatedAtMs: nowMs
                                                )
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    expandedSection = nil
                                                }
                                            } label: {
                                                HStack {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(store.reciterDisplayName(reciter, language: activeLanguage))
                                                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                                                            .foregroundStyle(theme.text)
                                                        Text(localizedReciterSubtitle(reciter))
                                                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                                                            .foregroundStyle(theme.textSecondary.opacity(0.75))
                                                    }
                                                    Spacer()
                                                    if isSelected {
                                                        BayaanExtendedIconView(
                                                            .featherCheck,
                                                            size: BayaanScale.ms(16),
                                                            color: theme.text.opacity(0.75)
                                                        )
                                                    }
                                                }
                                                .padding(.vertical, BayaanScale.ms(11))
                                                .padding(.horizontal, BayaanScale.ms(16))
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .frame(maxHeight: BayaanScale.ms(220))
                                .background(
                                    theme.text.opacity(0.03),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                                .padding(.bottom, BayaanScale.ms(8))
                            }
                        }
                        .padding(.bottom, BayaanScale.ms(20))

                        // Section 3: Play speed (`MushafPlayerOptionsSheet.tsx:619-640,896-906`)
                        VStack(alignment: .leading, spacing: 0) {
                            sectionLabel(
                                t("sheets:repeat.playSpeed", fallbackEn: "Play speed", fallbackAr: "سرعة التشغيل"),
                                theme: theme
                            )
                            HStack(spacing: BayaanScale.ms(8)) {
                                ForEach(mushafAudioSpeeds, id: \.self) { rate in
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
                .frame(height: cappedScrollHeight)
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
                        guard canPlay else { return }
                        if let chosen = selectedReciterId, !chosen.isEmpty, store.activeReciterId != chosen {
                            store.selectReciter(chosen)
                        }
                        let start = VerseKey(surah: startSurah, ayah: startAyah)
                        let end = VerseKey(surah: endSurah, ayah: endAyah)
                        if verseRepeat != 1 || rangeRepeat != 1 {
                            store.configureAbRepeat(
                                startVerse: start,
                                endVerse: end,
                                verseRepeatCount: verseRepeat,
                                rangeRepeatCount: rangeRepeat
                            )
                        } else {
                            // Even at `1x / 1x`, `playMushafSelection` enforces the chosen `end`
                            // boundary cleanly (both same-surah and cross-surah) and clears A-B repeat (`D3-03`).
                            store.playMushafSelection(startVerse: start, endVerse: end)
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
            seedInitialRange()
            seedInitialReciter()
        }
        .onChange(of: expandedSection) { _, next in
            if next == .reciter {
                sheetCoordinator?.registerInlineOverlay(sheetId: .mushafReciterPicker) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expandedSection = nil
                    }
                }
            } else {
                sheetCoordinator?.clearInlineOverlay(sheetId: .mushafReciterPicker)
            }
        }
        .onDisappear {
            sheetCoordinator?.clearInlineOverlay(sheetId: .mushafReciterPicker)
        }
    }

    private func seedInitialReciter() {
        store.syncPreferredReciter()
        if let saved = try? store.engine.getPreference(key: Self.reciterPrefKey), !saved.isEmpty {
            selectedReciterId = saved
            return
        }
        if let defaultId = (try? store.engine.getAppSettings())?.defaultReciterId, !defaultId.isEmpty {
            selectedReciterId = defaultId
            return
        }
        if !store.activeReciterId.isEmpty {
            selectedReciterId = store.activeReciterId
            return
        }
        selectedReciterId = nil
    }

    private func seedInitialRange() {
        if store.hasActiveAbRepeat,
           let rangeStart = store.repeatRangeStart,
           let rangeEnd = store.repeatRangeEnd {
            startSurah = rangeStart.surah
            startAyah = rangeStart.ayah
            endSurah = rangeEnd.surah
            endAyah = rangeEnd.ayah
            verseRepeat = store.verseRepeatCount
            rangeRepeat = store.rangeRepeatCount
            return
        }
        if store.isAudioActive,
           let rangeStart = store.repeatRangeStart,
           let rangeEnd = store.repeatRangeEnd {
            startSurah = rangeStart.surah
            startAyah = rangeStart.ayah
            endSurah = rangeEnd.surah
            endAyah = rangeEnd.ayah
            verseRepeat = store.verseRepeatCount
            rangeRepeat = store.rangeRepeatCount
            return
        }
        if let active = store.activePlayingVerse {
            startSurah = active.surah
            startAyah = active.ayah
            endSurah = active.surah
            endAyah = QuranCatalog.verseCount(forSurah: active.surah)
            return
        }
        if let layout = store.loadedPages[store.currentPage] {
            let keys = layout.lines.flatMap { $0.words.map(\.verseKey) }.filter { $0.ayah > 0 }
            if let first = keys.first, let last = keys.last {
                startSurah = first.surah
                startAyah = first.ayah
                endSurah = last.surah
                endAyah = last.ayah
                return
            }
        }
        if let primary = MushafMetadata.primarySurahForPage(store.currentPage, surahs: store.surahs, script: store.script) {
            startSurah = primary.id
            startAyah = 1
            endSurah = primary.id
            endAyah = primary.versesCount
        }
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
                let count = max(1, Int(QuranCatalog.verseCount(forSurah: surahId)))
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
                        ForEach(1...count, id: \.self) { ayah in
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
