import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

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

    /// The surah the store's page was opened for (`askedSurah`, `components/mushaf/main.tsx`), else the page's
    /// own (`pageToSurah`, `mushafLayout.ts`).
    private var resolvedSurahTitle: String {
        guard let store, !store.surahs.isEmpty,
              let surah = currentPage == store.currentPage
                  ? store.headerSurah
                  : MushafMetadata.primarySurahForPage(currentPage, surahs: store.surahs, script: store.script)
        else { return surahTitle }
        let preferred = isRTL ? surah.nameArabic : surah.name
        return preferred.isEmpty ? surah.name : preferred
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
        guard let url = Self.pageShareURL(engine: store?.engine, page: currentPage, isDark: themeSpec.isDark)
        else { return }
        BayaanAnalytics.track(.shareCreated(url: url.absoluteString))
        M5ShareSheetPresenter.present(items: [url])
    }

    /// iOS shares the link alone, so the recipient sees its preview (`shareUrl`, `utils/shareUtils.ts`).
    static func pageShareURL(engine: (any BayaanEngineProtocol)?, page: UInt16, isDark: Bool) -> URL? {
        engine.flatMap { URL(string: $0.shareMushafUrl(page: page, isLightTheme: !isDark)) }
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

    /// The label replaces the combined children, so it must carry the reason as well as the title.
    nonisolated static func spokenLabel(title: String, message: String?) -> String {
        [title, message ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    /// The banner leaves by itself, so VoiceOver is told when it comes up.
    @MainActor
    private func announce() {
        #if os(iOS)
        UIAccessibility.post(
            notification: .announcement,
            argument: Self.spokenLabel(title: notice.title, message: notice.message)
        )
        #endif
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
        .accessibilityLabel(Self.spokenLabel(title: notice.title, message: notice.message))
        .accessibilityHint(language.isRTL ? "اضغط للإغلاق" : "Tap to dismiss")
        .accessibilityIdentifier("mushaf_toast_banner")
        .task(id: notice.id) { @MainActor in announce() }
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
