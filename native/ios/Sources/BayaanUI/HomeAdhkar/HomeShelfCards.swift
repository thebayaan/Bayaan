import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Pure UIKit System Share Presenter (Zero PHPhotoLibrary)

@MainActor
public enum BayaanSystemSharePresenter {
    public static func present(items: [Any]) {
        guard !items.isEmpty else { return }
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        guard var presenter = keyWindow?.rootViewController else { return }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }

        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true)
        #endif
    }

    public static func presentURL(_ urlString: String, title: String? = nil) {
        var items: [Any] = []
        if let title, !title.isEmpty {
            items.append(title)
        }
        if let url = URL(string: urlString) {
            items.append(url)
        } else {
            items.append(urlString)
        }
        present(items: items)
    }
}

// MARK: - Animated Now-Playing Bars (`components/NowPlayingIndicator.tsx` 1:1)

public struct HomeNowPlayingBarsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bayaanPageIsUnseen) private var isUnseen

    public let size: CGFloat
    public let color: Color
    public let isPlaying: Bool
    public let isScreenActive: Bool

    public init(
        size: CGFloat = 12,
        color: Color,
        isPlaying: Bool = true,
        isScreenActive: Bool = true
    ) {
        self.size = size
        self.color = color
        self.isPlaying = isPlaying
        self.isScreenActive = isScreenActive
    }

    private static let stillScales: [CGFloat] = [0.45, 0.85, 0.60]
    private static let phaseOffsets: [Double] = [0.0, 0.18, 0.36]

    public var body: some View {
        let isMoving = isPlaying && isScreenActive && !reduceMotion
        let barWidth = max(1.8, size * 0.22)
        let gap = max(1.2, size * 0.14)

        PlayingBarsCanvas(isMoving: isMoving && !isUnseen, size: CGSize(width: size, height: size)) { context, area, t in
            let start = (area.width - 3 * barWidth - 2 * gap) / 2
            for index in 0..<3 {
                var scale = Self.stillScales[index]
                if isMoving {
                    let phase = (t / 0.42 + Self.phaseOffsets[index]).truncatingRemainder(dividingBy: 1.0)
                    let wave = 0.5 - 0.5 * cos(phase * .pi * 2.0)
                    scale = 0.25 + CGFloat(wave) * 0.75
                }
                let height = max(2, size * scale)
                let bar = CGRect(
                    x: start + CGFloat(index) * (barWidth + gap), y: area.height - height, width: barWidth, height: height
                )
                context.fill(Path(roundedRect: bar, cornerRadius: barWidth * 0.5, style: .continuous), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Follow-Along Badge (`BrowseReciterCard.tsx` / `CircularReciterCard.tsx`)

public struct HomeFollowAlongBadgeView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let onDarkImage: Bool
    public let engine: (any BayaanEngineProtocol)?

    public init(onDarkImage: Bool = false, engine: (any BayaanEngineProtocol)? = nil) {
        self.onDarkImage = onDarkImage
        self.engine = engine
    }

    static func label(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanLocalizedText.t(
            engine,
            "collection:followAlongBadge",
            language: language,
            en: "Follow Along",
            ar: "المتابعة مع التلاوة"
        )
    }

    public var body: some View {
        let fg: Color = onDarkImage ? Color.white.opacity(0.92) : theme.textSecondary
        let label = Self.label(engine: engine, language: language)
        HStack(spacing: BayaanScale.ms(3)) {
            BayaanIconView(.locate, size: BayaanScale.ms(9), color: fg)
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: language))
                .foregroundStyle(fg)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .allowsTightening(true)
        }
        .padding(.horizontal, BayaanScale.ms(6))
        .padding(.vertical, BayaanScale.ms(2))
        .background(
            onDarkImage ? Color.white.opacity(0.18) : theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
        )
    }
}

// MARK: - Self-Contained Reciter Portrait View (Zero Coupling to Sibling Files)

public struct HomeReciterPortraitView: View {
    @Environment(\.bayaanTheme) private var theme

    public let reciterId: String?
    public let slug: String?
    public let name: String?
    public let imageUrl: String?
    public let maxPixelSize: Int
    public let isUploadPlaceholder: Bool

    @State private var bundledImage: BayaanPlatformImage?

    public init(
        reciterId: String? = nil,
        slug: String? = nil,
        name: String? = nil,
        imageUrl: String? = nil,
        maxPixelSize: Int = 360,
        isUploadPlaceholder: Bool = false
    ) {
        self.reciterId = reciterId
        self.slug = slug
        self.name = name
        self.imageUrl = imageUrl
        self.maxPixelSize = maxPixelSize
        self.isUploadPlaceholder = isUploadPlaceholder
        let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
            slug: slug,
            id: reciterId,
            name: name,
            maxPixelSize: maxPixelSize
        )
        self._bundledImage = State(initialValue: cached)
    }

    private var lookupKey: String {
        "\(slug ?? "")|\(reciterId ?? "")|\(name ?? "")|\(maxPixelSize)"
    }

    /// The catalogue's photo. It wins over the bundled one (`ReciterImage.tsx`).
    static func catalogPhotoURL(_ imageUrl: String?) -> URL? {
        guard let imageUrl, !imageUrl.isEmpty else { return nil }
        return URL(string: imageUrl)
    }

    public var body: some View {
        ZStack {
            theme.text.opacity(theme.isDarkMode ? 0.08 : 0.06)

            if let url = Self.catalogPhotoURL(imageUrl) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        bundledPhotoOrIcon
                    }
                }
            } else {
                bundledPhotoOrIcon
            }
        }
        .clipped()
        .task(id: lookupKey) {
            guard !isUploadPlaceholder else { return }
            if let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: maxPixelSize
            ) {
                bundledImage = cached
                return
            }
            bundledImage = await BayaanAssetResolver.shared.loadReciterPortraitAsync(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: maxPixelSize
            )
        }
    }

    @ViewBuilder
    private var bundledPhotoOrIcon: some View {
        if let bundledImage {
            #if os(iOS)
            Image(uiImage: bundledImage)
                .resizable()
                .scaledToFill()
            #elseif os(macOS)
            Image(nsImage: bundledImage)
                .resizable()
                .scaledToFill()
            #endif
        } else {
            placeholderIcon
        }
    }

    private var placeholderIcon: some View {
        Image(systemName: isUploadPlaceholder ? "waveform" : "person.fill")
            .font(.system(size: BayaanScale.ms(22), weight: .medium))
            .foregroundStyle(theme.text.opacity(0.32))
    }
}

// MARK: - Recent Card Text

enum HomeRecentCardText {
    /// The player saves the names it showed for every track, in the language of that moment. They
    /// are the real names of an upload, but only the last resort for a catalogue recitation.
    static func reciterName(
        for entry: ListeningHistoryRecord,
        reciter: CatalogReciter?,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let saved = nonEmpty(entry.artistOverride)
        let current = reciter.map { reciter in
            engine.map { M5Formatting.reciterDisplayName(reciter, engine: $0, language: language) }
                ?? M5Formatting.reciterDisplayName(reciter, language: language)
        }
        if isUpload(entry) {
            return saved ?? current ?? BayaanLocalizedText.t(
                engine,
                "home:home.myRecitations",
                language: language,
                en: "My Recitations",
                ar: "تلاواتي"
            )
        }
        return current ?? saved ?? BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
    }

    /// `surahName` is in the current language. `uploadTitle` names an upload that has no saved title.
    static func surahTitle(
        for entry: ListeningHistoryRecord,
        surahName: String,
        uploadTitle: String? = nil
    ) -> String {
        let saved = nonEmpty(entry.titleOverride)
        if isUpload(entry) {
            return saved ?? uploadTitle ?? surahName
        }
        return entry.surahNumber == nil ? (saved ?? surahName) : surahName
    }

    /// The saved duration can be a guess, so it only stands in until the player knows the real one.
    static func durationMs(live: UInt64?, saved: UInt64) -> UInt64 {
        guard let live, live > 0 else { return saved }
        return live
    }

    /// Rust words the remaining time in English ("12m"). Anything else, such as the dash for an
    /// unknown duration, is returned as it is.
    static func remainingTime(
        _ label: String,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        guard let engine, let unit = label.last, let value = Int64(label.dropLast()) else { return label }
        let number = engine.formatNumber(value)
        let key: String
        let arabic: String
        switch unit {
        case "s": (key, arabic) = ("home:duration.seconds", "\(number) ث")
        case "m": (key, arabic) = ("home:duration.minutes", "\(number) د")
        case "h": (key, arabic) = ("home:duration.hours", "\(number) س")
        default: return label
        }
        return BayaanLocalizedText.tWith(
            engine,
            key,
            params: [TranslationParam(key: "value", value: number)],
            language: language,
            en: "\(number)\(unit)",
            ar: arabic
        )
    }

    static func isUpload(_ entry: ListeningHistoryRecord) -> Bool {
        entry.isUserUpload || nonEmpty(entry.userRecitationId) != nil
    }

    private static func nonEmpty(_ text: String?) -> String? {
        text.flatMap { $0.isEmpty ? nil : $0 }
    }
}

// MARK: - Card Long Press

/// Without an action there is no gesture, so that a context menu gets the press to itself.
struct HomeCardLongPressModifier: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content
                .bayaanTapBeforeLongPress()
                .onLongPressGesture(minimumDuration: 0.42) {
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    action()
                }
        } else {
            content
        }
    }
}
