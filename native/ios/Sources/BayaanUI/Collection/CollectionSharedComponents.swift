import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact `ProfileIcon` SVG (`components/Icons.tsx:147-161`)

public struct CollectionProfileIconView: View {
    public var size: CGFloat
    public var color: Color
    public var filled: Bool

    public init(size: CGFloat = 22, color: Color = .primary, filled: Bool = true) {
        self.size = size
        self.color = color
        self.filled = filled
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24.0
            let dx = (canvasSize.width - 24.0 * scale) * 0.5
            let dy = (canvasSize.height - 24.0 * scale) * 0.5
            context.translateBy(x: dx, y: dy)
            context.scaleBy(x: scale, y: scale)

            let bodyPath = SVGPathParser.parseRaw(
                "M4 18C4 15.7908 5.79086 14 8 14H16C18.2091 14 20 15.7908 20 18V18C20 19.1045 19.1046 20 18 20H6C4.89543 20 4 19.1045 4 18V18Z"
            )
            let headPath = Path(ellipseIn: CGRect(x: 9, y: 4, width: 6, height: 6))

            if filled {
                context.fill(bodyPath, with: .color(color))
                context.fill(headPath, with: .color(color))
            } else {
                let stroke = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                context.stroke(bodyPath, with: .color(color), style: stroke)
                context.stroke(headPath, with: .color(color), style: stroke)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - iPad 720pt Sub-Screen Width Capping (`MaxWidthContainer.tsx:30-43`)

/// Centers child content horizontally at `maxWidth = 720pt` on iPad while preserving full width on iPhone,
/// matching `capScreensExcept(['index'])` in `app/(tabs)/(c.collection)/_layout.tsx`.
public struct CollectionMaxWidthContainer<Content: View>: View {
    public let maxWidth: CGFloat
    public let content: () -> Content

    public init(maxWidth: CGFloat = 720, @ViewBuilder content: @escaping () -> Content) {
        self.maxWidth = maxWidth
        self.content = content
    }

    public var body: some View {
        if BayaanScale.isTablet {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                content()
                    .frame(maxWidth: maxWidth)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        } else {
            content()
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Centered Hero Circle & Action Buttons (`downloads.tsx`, `playlists.tsx`, `LovedHeader.tsx`, `uploads.tsx`)

/// The sizes under the hero icon, which differ between RN's pages.
public enum CollectionHeroStyle: Sendable {
    /// `downloads.tsx`, `uploads.tsx`, `LovedHeader.tsx`, `PlaylistHeader.tsx`
    case standard
    /// `playlists.tsx`, `favorite-reciters.tsx`: more room below.
    case aboveActionBar
    /// `bookmarks.tsx`, `notes.tsx`: a larger title and a secondary count.
    case savedVerses
}

public struct CollectionHeroHeader<HeroGlyph: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let subtitle: String
    public let optionsMenuModel: OptionsMenuModel?
    public let onPhoneOptionsFallback: (() -> Void)?
    public let onPlayAll: (() -> Void)?
    public let onShuffle: (() -> Void)?
    /// Disables Play and Shuffle only: an empty playlist can still be renamed or deleted.
    public let actionsDisabled: Bool
    public let style: CollectionHeroStyle
    public let heroGlyph: () -> HeroGlyph

    public init(
        title: String,
        subtitle: String,
        optionsMenuModel: OptionsMenuModel? = nil,
        onPhoneOptionsFallback: (() -> Void)? = nil,
        onPlayAll: (() -> Void)? = nil,
        onShuffle: (() -> Void)? = nil,
        actionsDisabled: Bool = false,
        style: CollectionHeroStyle = .standard,
        @ViewBuilder heroGlyph: @escaping () -> HeroGlyph
    ) {
        self.title = title
        self.subtitle = subtitle
        self.optionsMenuModel = optionsMenuModel
        self.onPhoneOptionsFallback = onPhoneOptionsFallback
        self.onPlayAll = onPlayAll
        self.onShuffle = onShuffle
        self.actionsDisabled = actionsDisabled
        self.style = style
        self.heroGlyph = heroGlyph
    }

    private var bottomPadding: CGFloat {
        switch style {
        case .standard: 10
        case .aboveActionBar: 30
        case .savedVerses: 24
        }
    }

    public var body: some View {
        let isSavedVerses = style == .savedVerses
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(theme.textSecondary.opacity(0.10))
                        .frame(width: BayaanScale.ms(64), height: BayaanScale.ms(64))
                    Circle()
                        .fill(theme.textSecondary.opacity(0.08))
                        .frame(width: BayaanScale.ms(56), height: BayaanScale.ms(56))
                    heroGlyph()
                }
                .padding(.bottom, BayaanScale.ms(12))

                Text(title)
                    .bayaanTextStyle(
                        size: BayaanScale.ms(isSavedVerses ? 22 : 17),
                        weight: .bold,
                        language: language,
                        tracking: isSavedVerses ? 0 : -0.3
                    )
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, BayaanScale.ms(isSavedVerses ? 4 : 8))

                Text(subtitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(isSavedVerses ? 14 : 12), weight: .regular, language: language))
                    .foregroundStyle(isSavedVerses ? theme.textSecondary : theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, isSavedVerses ? 0 : BayaanScale.ms(8))
            }
            .padding(.top, BayaanScale.ms(isSavedVerses ? 24 : 16))
            .padding(.bottom, BayaanScale.ms(bottomPadding))
            .padding(.horizontal, BayaanScale.ms(20))

            if optionsMenuModel != nil || onPlayAll != nil || onShuffle != nil {
                HStack(spacing: BayaanScale.ms(16)) {
                    if let optionsMenuModel {
                        OptionsMenuView(
                            model: optionsMenuModel,
                            trigger: .tap,
                            accessibilityLabel: language == .ar ? "خيارات إضافية" : "More options",
                            accessibilityIdentifier: "collection_header_options_button",
                            onPhoneFallback: onPhoneOptionsFallback
                        ) {
                            Image(systemName: "ellipsis")
                                .font(.system(size: BayaanScale.ms(18), weight: .semibold))
                                .foregroundStyle(theme.text)
                                .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                .background(
                                    theme.textSecondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                        }
                    }

                    if let onPlayAll {
                        Button {
                            #if os(iOS)
                            BayaanHaptics.impact(.light)
                            #endif
                            onPlayAll()
                        } label: {
                            BayaanIconView(.play, size: BayaanScale.ms(16), color: theme.background)
                                .padding(.leading, BayaanScale.ms(3))
                                .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                .background(
                                    theme.text,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                        }
                        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
                        .disabled(actionsDisabled)
                        .opacity(actionsDisabled ? 0.4 : 1.0)
                        .accessibilityLabel(language == .ar ? "تشغيل الكل" : "Play All")
                        .accessibilityIdentifier("collection_header_play_button")
                    }

                    if let onShuffle {
                        Button {
                            #if os(iOS)
                            BayaanHaptics.impact(.light)
                            #endif
                            onShuffle()
                        } label: {
                            BayaanIconView(.shuffle, size: BayaanScale.ms(20), color: theme.text)
                                .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                .background(
                                    theme.textSecondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                        }
                        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
                        .disabled(actionsDisabled)
                        .opacity(actionsDisabled ? 0.4 : 1.0)
                        .accessibilityLabel(language == .ar ? "تشغيل عشوائي" : "Shuffle")
                        .accessibilityIdentifier("collection_header_shuffle_button")
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, BayaanScale.ms(4))
                .padding(.bottom, BayaanScale.ms(12))
                .padding(.horizontal, BayaanScale.ms(20))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Full-Width Secondary Action Bar (`+ Add to Collection` / `+ Create New Playlist` / `+ Upload Recitation`)

public struct CollectionActionBarButton: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let systemImage: String
    /// Shows a spinner in place of the icon and disables the button.
    public let isLoading: Bool
    public let accessibilityId: String?
    public let action: () -> Void

    public init(
        title: String,
        systemImage: String = "plus",
        isLoading: Bool = false,
        accessibilityId: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.accessibilityId = accessibilityId
        self.action = action
    }

    public var body: some View {
        Button {
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
            action()
        } label: {
            HStack(spacing: BayaanScale.ms(8)) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else if systemImage == "plus" {
                    BayaanExtendedIconView(.featherPlus, size: BayaanScale.ms(16), color: theme.textSecondary)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                }
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(12))
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
        .disabled(isLoading)
        .padding(.horizontal, BayaanScale.ms(16))
        .accessibilityIdentifier(accessibilityId ?? "collection_action_bar")
    }
}

// MARK: - Centered Empty State (`downloads.tsx`, `bookmarks.tsx`, `notes.tsx`, `uploads.tsx`)

public struct CollectionEmptyStateView<Glyph: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let subtitle: String
    public let actionTitle: String?
    public let actionSystemImage: String
    /// Shows a spinner in place of the action's icon and disables it.
    public let isLoading: Bool
    public let ignoresSafeArea: Bool
    public let action: (() -> Void)?
    public let glyph: () -> Glyph

    public init(
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        actionSystemImage: String = "plus",
        isLoading: Bool = false,
        ignoresSafeArea: Bool = true,
        action: (() -> Void)? = nil,
        @ViewBuilder glyph: @escaping () -> Glyph
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.actionSystemImage = actionSystemImage
        self.isLoading = isLoading
        self.ignoresSafeArea = ignoresSafeArea
        self.action = action
        self.glyph = glyph
    }

    public var body: some View {
        VStack(spacing: 0) {
            glyph()
                .padding(.bottom, BayaanScale.ms(16))

            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.bottom, BayaanScale.ms(8))

            Text(subtitle)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, BayaanScale.ms(20))

            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: BayaanScale.ms(8)) {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else if actionSystemImage == "plus" {
                            BayaanExtendedIconView(.featherPlus, size: BayaanScale.ms(16), color: theme.textSecondary)
                        } else {
                            Image(systemName: actionSystemImage)
                                .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                        }
                        Text(actionTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    }
                    .foregroundStyle(theme.textSecondary)
                    .padding(.vertical, BayaanScale.ms(12))
                    .padding(.horizontal, BayaanScale.ms(32))
                    .background(
                        theme.text.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.97))
                .disabled(isLoading)
            }
        }
        .padding(.horizontal, BayaanScale.ms(32))
        .padding(.bottom, BayaanScale.ms(60))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .modifier(CollectionEmptySafeAreaModifier(enabled: ignoresSafeArea))
    }
}

private struct CollectionEmptySafeAreaModifier: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.ignoresSafeArea()
        } else {
            content
        }
    }
}

// MARK: - Reciter Portrait Image (`components/ReciterImage.tsx` 1:1)

public struct CollectionReciterImageView: View {
    @Environment(\.bayaanTheme) private var theme

    public let reciterId: String?
    public let slug: String?
    public let name: String
    public let imageUrl: String?
    public let size: CGFloat
    public let cornerRadius: CGFloat
    public let placeholderIconSize: CGFloat

    /// Kept with its key, so a reused view never shows the previous reciter's portrait.
    @State private var loadedPortrait: (key: String, image: BayaanPlatformImage)?

    public init(
        reciterId: String? = nil,
        slug: String? = nil,
        name: String,
        imageUrl: String?,
        size: CGFloat,
        cornerRadius: CGFloat = 10,
        placeholderIconSize: CGFloat = 20
    ) {
        self.reciterId = reciterId
        self.slug = slug
        self.name = name
        self.imageUrl = imageUrl
        self.size = size
        self.cornerRadius = cornerRadius
        self.placeholderIconSize = placeholderIconSize
        let px = max(120, Int(size * 3))
        let key = Self.portraitKey(reciterId: reciterId, slug: slug, name: name, pixelSize: px)
        let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
            slug: slug,
            id: reciterId,
            name: name,
            maxPixelSize: px
        )
        self._loadedPortrait = State(initialValue: cached.map { (key: key, image: $0) })
    }

    nonisolated static func portraitKey(reciterId: String?, slug: String?, name: String, pixelSize: Int) -> String {
        "\(reciterId ?? "")|\(slug ?? "")|\(name)|\(pixelSize)"
    }

    public var body: some View {
        let px = max(120, Int(size * 3))
        let key = Self.portraitKey(reciterId: reciterId, slug: slug, name: name, pixelSize: px)
        let loadedImage = loadedPortrait?.key == key ? loadedPortrait?.image : nil
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            // The catalogue's photo wins over the bundled one (`ReciterImage.tsx`).
            if let raw = imageUrl, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image.resizable().scaledToFill()
                    default:
                        bundledPhotoOrPlaceholder(loadedImage, pixelSize: px)
                    }
                }
            } else {
                bundledPhotoOrPlaceholder(loadedImage, pixelSize: px)
            }
        }
        .frame(width: size, height: size)
        .background(theme.card)
        .clipShape(shape)
        .task(id: key) {
            guard loadedPortrait?.key != key else { return }
            let image = await BayaanAssetResolver.shared.loadReciterPortraitAsync(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: px
            )
            guard !Task.isCancelled else { return }
            loadedPortrait = image.map { (key: key, image: $0) }
        }
    }

    @ViewBuilder
    private func bundledPhotoOrPlaceholder(_ loadedImage: BayaanPlatformImage?, pixelSize: Int) -> some View {
        if let localImage = loadedImage ?? BayaanAssetResolver.shared.cachedReciterPortrait(
            slug: slug,
            id: reciterId,
            name: name,
            maxPixelSize: pixelSize
        ) {
            #if os(iOS)
            Image(uiImage: localImage)
                .resizable()
                .scaledToFill()
            #elseif os(macOS)
            Image(nsImage: localImage)
                .resizable()
                .scaledToFill()
            #endif
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            theme.card
            CollectionProfileIconView(
                size: placeholderIconSize,
                color: theme.textSecondary.opacity(0.45),
                filled: true
            )
        }
    }
}

// MARK: - Collection Window Width

private struct CollectionWindowWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// Width of the app window, for iPad page margins; nil when no parent supplied it.
    var collectionWindowWidth: CGFloat? {
        get { self[CollectionWindowWidthKey.self] }
        set { self[CollectionWindowWidthKey.self] = newValue }
    }
}

struct CollectionListBottomPaddingKey: EnvironmentKey {
    static let defaultValue: CGFloat = 108
}

extension EnvironmentValues {
    /// Space under a Collection list for the phone's floating mini player. The tablet shell docks the
    /// player in its sidebar and sets this to 0 (`libraryListBottomPadding`).
    var collectionListBottomPadding: CGFloat {
        get { self[CollectionListBottomPaddingKey.self] }
        set { self[CollectionListBottomPaddingKey.self] = newValue }
    }
}

// MARK: - Title That Fades In On Scroll (`useCollectionNativeHeader.tsx`)

/// Read only by the bar title, so that scrolling does not redraw the list.
@MainActor
@Observable
final class CollectionScrollTitleState {
    var opacity: Double = 0

    init() {}

    /// Hidden until 80 pt, fully shown from 120 pt. The offset counts from the top of the window, as in
    /// RN, whose list starts under the transparent bar: the large title is then behind the bar.
    nonisolated static func opacity(scrollOffset: CGFloat) -> Double {
        min(1, max(0, Double((scrollOffset - 80) / 40)))
    }
}

private struct CollectionScrollBarTitle: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let title: String
    let hasContent: Bool
    let state: CollectionScrollTitleState

    var body: some View {
        Text(title)
            .font(BayaanFont.ui(size: 17, weight: .semibold, language: language))
            .foregroundStyle(theme.text)
            .lineLimit(1)
            .opacity(hasContent ? state.opacity : 1)
    }
}

extension View {
    /// Goes on the screen around the `ScrollView`; its content takes `collectionScrollTitleContent`.
    /// An empty screen has no large title, so the bar always shows it there.
    func collectionScrollTitleBar(_ title: String, hasContent: Bool, state: CollectionScrollTitleState) -> some View {
        navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    CollectionScrollBarTitle(title: title, hasContent: hasContent, state: state)
                }
            }
    }

    func collectionScrollTitleContent(_ state: CollectionScrollTitleState) -> some View {
        onGeometryChange(for: Double.self) { proxy in
            CollectionScrollTitleState.opacity(scrollOffset: -proxy.frame(in: .global).minY)
        } action: { opacity in
            state.opacity = opacity
        }
    }
}

// MARK: - Thin System `UIActivityViewController` Share Presenter (ZERO `PHPhotoLibrary`)

#if os(iOS)
public struct CollectionActivityShareSheet: UIViewControllerRepresentable {
    public let items: [Any]

    public init(items: [Any]) {
        self.items = items
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
