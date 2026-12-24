import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Reciter Portrait Image Components (Preserved Public API)

/// A decoded portrait and the reciter it shows. SwiftUI keeps the state of a view that is given
/// another reciter, so the image counts only for its own key.
struct LoadedReciterPortrait {
    let key: String
    let image: BayaanPlatformImage?

    func image(for key: String) -> BayaanPlatformImage? {
        self.key == key ? image : nil
    }
}

public struct ReciterPortraitFillView: View {
    @Environment(\.bayaanTheme) private var theme
    public let name: String
    public let slug: String?
    public let imageUrl: String?

    @State private var portrait: LoadedReciterPortrait

    public init(name: String, slug: String? = nil, imageUrl: String? = nil) {
        self.name = name
        self.slug = slug
        self.imageUrl = imageUrl
        self._portrait = State(
            initialValue: LoadedReciterPortrait(
                key: Self.lookupKey(slug: slug, name: name),
                image: BayaanAssetResolver.shared.cachedReciterPortrait(slug: slug, name: name, maxPixelSize: 360)
            )
        )
    }

    private static func lookupKey(slug: String?, name: String) -> String {
        "\(slug ?? "")|\(name)"
    }

    public var body: some View {
        let lookupKey = Self.lookupKey(slug: slug, name: name)
        ZStack {
            // The catalogue's photo wins over the bundled one (`ReciterImage.tsx`).
            if let url = HomeReciterPortraitView.catalogPhotoURL(imageUrl) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        bundledPortrait
                    }
                }
            } else {
                bundledPortrait
            }
        }
        .task(id: lookupKey) {
            guard portrait.image(for: lookupKey) == nil else { return }
            let loaded = await BayaanAssetResolver.shared.loadReciterPortraitAsync(slug: slug, name: name, maxPixelSize: 360)
            guard !Task.isCancelled else { return }
            portrait = LoadedReciterPortrait(key: lookupKey, image: loaded)
        }
    }

    @ViewBuilder
    private var bundledPortrait: some View {
        let lookupKey = Self.lookupKey(slug: slug, name: name)
        if let localImage = portrait.image(for: lookupKey) ?? BayaanAssetResolver.shared.cachedReciterPortrait(slug: slug, name: name, maxPixelSize: 360) {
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
            fallbackPlaceholder
        }
    }

    private var fallbackPlaceholder: some View {
        ZStack {
            theme.text.opacity(0.06)
            Image(systemName: "person.fill")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(theme.textSecondary.opacity(0.32))
        }
    }
}

/// Circular reciter avatar resolving downsampled bundled portraits asynchronously off the main thread.
public struct ReciterAvatarView: View {
    @Environment(\.bayaanPalette) private var palette
    public let name: String
    public let imageUrl: String?
    public let size: CGFloat

    @State private var portrait: LoadedReciterPortrait

    public init(name: String, imageUrl: String?, size: CGFloat) {
        self.name = name
        self.imageUrl = imageUrl
        self.size = size
        let px = max(120, Int(size * 3))
        self._portrait = State(
            initialValue: LoadedReciterPortrait(
                key: name,
                image: BayaanAssetResolver.shared.cachedReciterPortrait(name: name, maxPixelSize: px)
            )
        )
    }

    private var initials: String {
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    public var body: some View {
        let px = max(120, Int(size * 3))
        Group {
            // The catalogue's photo wins over the bundled one (`ReciterImage.tsx`).
            if let url = HomeReciterPortraitView.catalogPhotoURL(imageUrl) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        bundledPortrait
                    }
                }
            } else {
                bundledPortrait
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: name) {
            guard portrait.image(for: name) == nil else { return }
            let loaded = await BayaanAssetResolver.shared.loadReciterPortraitAsync(name: name, maxPixelSize: px)
            guard !Task.isCancelled else { return }
            portrait = LoadedReciterPortrait(key: name, image: loaded)
        }
    }

    @ViewBuilder
    private var bundledPortrait: some View {
        let px = max(120, Int(size * 3))
        if let localImage = portrait.image(for: name) ?? BayaanAssetResolver.shared.cachedReciterPortrait(name: name, maxPixelSize: px) {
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
            Circle().fill(palette.primaryAccent.opacity(0.14))
            Text(initials.isEmpty ? "Q" : initials)
                .font(.system(size: size * 0.34, weight: .bold))
                .foregroundStyle(palette.primaryAccent)
        }
    }
}
