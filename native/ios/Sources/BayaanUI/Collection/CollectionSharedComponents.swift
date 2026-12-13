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

// MARK: - Exact 7 Ordered Collection Categories (ZERO Highlights Category)

public enum CollectionCategoryKind: String, CaseIterable, Hashable, Sendable, Identifiable {
    case playlists
    case reciters
    case downloads
    case loved
    case bookmarks
    case notes
    case uploads

    public var id: String { rawValue }

    public var tintHex: String {
        switch self {
        case .playlists: return "#6366F1"
        case .reciters: return "#3B82F6"
        case .downloads: return "#10AC84"
        case .loved: return "#FF6B6B"
        case .bookmarks: return "#F59E0B"
        case .notes: return "#3B82F6"
        case .uploads: return "#8B5CF6"
        }
    }

    public var tintColor: Color {
        Color(bayaanHex: tintHex)
    }

    public var accessibilityId: String {
        "collection_category_\(rawValue)"
    }

    public func label(engine: any BayaanEngineProtocol) -> String {
        switch self {
        case .playlists: return Self.t(engine, "common:terms.playlists", fallback: "Playlists", arFallback: "قوائم التشغيل")
        case .reciters: return Self.t(engine, "common:terms.reciters", fallback: "Reciters", arFallback: "القرّاء")
        case .downloads: return Self.t(engine, "common:terms.downloads", fallback: "Downloads", arFallback: "التنزيلات")
        case .loved: return Self.t(engine, "collection:collectionScreen.loved", fallback: "Loved", arFallback: "المحبّبة")
        case .bookmarks: return Self.t(engine, "common:terms.bookmarks", fallback: "Bookmarks", arFallback: "العلامات المرجعية")
        case .notes: return Self.t(engine, "collection:collectionScreen.notes", fallback: "Notes", arFallback: "الملاحظات")
        case .uploads: return Self.t(engine, "common:terms.uploads", fallback: "Uploads", arFallback: "الملفات المستوردة")
        }
    }

    public func emptyText(engine: any BayaanEngineProtocol) -> String {
        switch self {
        case .playlists: return Self.t(engine, "collection:collectionScreen.empty.playlists", fallback: "Create your first playlist", arFallback: "أنشئ أول قائمة تشغيل")
        case .reciters: return Self.t(engine, "collection:collectionScreen.empty.reciters", fallback: "No favorites yet", arFallback: "لا توجد مفضلات بعد")
        case .downloads: return Self.t(engine, "collection:collectionScreen.empty.downloads", fallback: "No downloads yet", arFallback: "لا توجد تنزيلات بعد")
        case .loved: return Self.t(engine, "collection:collectionScreen.empty.loved", fallback: "No loved surahs yet", arFallback: "لا توجد سور محبّبة بعد")
        case .bookmarks: return Self.t(engine, "collection:collectionScreen.empty.bookmarks", fallback: "No bookmarks yet", arFallback: "لا توجد علامات مرجعية بعد")
        case .notes: return Self.t(engine, "collection:collectionScreen.empty.notes", fallback: "No notes yet", arFallback: "لا توجد ملاحظات بعد")
        case .uploads: return Self.t(engine, "collection:collectionScreen.empty.uploads", fallback: "No uploads yet", arFallback: "لا توجد ملفات مستوردة بعد")
        }
    }

    @MainActor
    @ViewBuilder
    public func iconView(size: CGFloat = 22, color: Color? = nil) -> some View {
        let fg = color ?? tintColor
        switch self {
        case .playlists:
            BayaanIconView(.playlist, size: size, color: fg)
        case .reciters:
            CollectionProfileIconView(size: size, color: fg, filled: true)
        case .downloads:
            BayaanIconView(.download, size: size, color: fg)
        case .loved:
            BayaanIconView(.heart, size: size, color: fg, filled: true)
        case .bookmarks:
            BayaanExtendedIconView(.featherBookmark, size: size, color: fg)
        case .notes:
            BayaanExtendedIconView(.featherFileText, size: size, color: fg)
        case .uploads:
            BayaanIconView(.microphone, size: size, color: fg)
        }
    }

    public static func t(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        fallback: String,
        arFallback: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let translated = engine.translateLocalized(key, localizeDigits: true)
        if !translated.isEmpty && translated != key {
            return translated
        }
        let resolved = language ?? engine.currentLanguage()
        if resolved == .ar, let arFallback {
            return arFallback
        }
        return fallback
    }

    public static func tOpt(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine {
            let translated = engine.translateLocalized(key, localizeDigits: true)
            if !translated.isEmpty && translated != key {
                return translated
            }
        }
        return language == .ar ? ar : en
    }

    public static func tWith(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        params: [TranslationParam],
        fallback: String,
        arFallback: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let translated = engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: true
        )
        if !translated.isEmpty && translated != key && !translated.contains("{{") {
            return translated
        }
        let resolved = language ?? engine.currentLanguage()
        let template = (resolved == .ar ? arFallback : nil) ?? fallback
        var result = template
        for param in params {
            result = result.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return engine.localizeDigits(language: resolved, text: result)
    }

    public static func tPlural(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        count: Int,
        params: [TranslationParam] = [],
        fallback: String,
        arFallback: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let formatted = engine.formatNumber(Int64(count))
        var allParams = params
        if !allParams.contains(where: { $0.key == "count" }) {
            allParams.append(TranslationParam(key: "count", value: formatted))
        }
        let localized = engine.translatePlural(
            key: key,
            count: Int64(count),
            params: allParams
        )
        if !localized.isEmpty && localized != key && !localized.contains("{{") {
            return localized
        }
        let resolved = language ?? engine.currentLanguage()
        let template = (resolved == .ar ? arFallback : nil) ?? fallback
        var result = template
        for param in allParams {
            result = result.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return engine.localizeDigits(language: resolved, text: result)
    }
}

public func collectionItemCountSubtitle(count: Int, emptyText: String, engine: any BayaanEngineProtocol) -> String {
    guard count > 0 else { return emptyText }
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "collection:collectionScreen.itemsCount",
        count: count,
        fallback: count == 1 ? "\(formatted) item" : "\(formatted) items",
        arFallback: count == 1 ? "عنصر واحد" : (count == 2 ? "عنصران" : "\(formatted) عناصر")
    )
}

public func collectionSurahCountLabel(count: Int, engine: any BayaanEngineProtocol) -> String {
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "common:counts.surahs",
        count: count,
        fallback: count == 1 ? "\(formatted) surah" : "\(formatted) surahs",
        arFallback: count == 0 ? "لا توجد سور" : (count == 1 ? "سورة واحدة" : (count == 2 ? "سورتان" : "\(formatted) سور"))
    )
}

public func collectionDownloadedSurahsLabel(
    count: Int,
    engine: any BayaanEngineProtocol,
    language: LanguageCode? = nil
) -> String {
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "collection:downloadsScreen.surahsDownloaded",
        count: count,
        fallback: count == 1 ? "\(formatted) surah downloaded" : "\(formatted) surahs downloaded",
        arFallback: count == 0 ? "لا توجد سور منزّلة" : (count == 1 ? "سورة واحدة منزّلة" : (count == 2 ? "سورتان منزّلتان" : "\(formatted) سور منزّلة")),
        language: language
    )
}

public func collectionRewayatCountLabel(
    count: Int,
    engine: any BayaanEngineProtocol,
    language: LanguageCode? = nil
) -> String {
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "sheets:favoriteReciters.rewayatCount",
        count: count,
        fallback: count == 1 ? "\(formatted) rewayah" : "\(formatted) rewayat",
        arFallback: count == 0 ? "لا توجد روايات" : (count == 1 ? "رواية واحدة" : (count == 2 ? "روايتان" : "\(formatted) روايات")),
        language: language
    )
}

public func collectionRewayahEntryDisplayName(
    slug: String,
    rawFallback: String,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    M5Formatting.localizedRewayahName(
        slug: slug,
        fallback: rawFallback,
        engine: engine,
        language: language
    )
}

public func collectionRecitationStyleDisplayName(
    _ rawStyle: String,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    M5Formatting.localizedRecitationStyleRaw(
        rawStyle,
        engine: engine,
        language: language
    )
}

public func collectionFormatStorageBytes(
    _ bytes: UInt64,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    let formatted = engine.formatStorageBytes(bytes: bytes, language: language)
    let translated = engine.translateWithLocalized(
        key: formatted.unitI18nKey,
        params: [TranslationParam(key: "value", value: formatted.value)],
        localizeDigits: true
    )
    if !translated.isEmpty && translated != formatted.unitI18nKey && !translated.contains("{{") {
        return translated
    }
    let unitAr: String
    let unitEn: String
    switch formatted.unit {
    case .bytes:
        unitAr = "بايت"
        unitEn = "Bytes"
    case .kb:
        unitAr = "كيلوبايت"
        unitEn = "KB"
    case .mb:
        unitAr = "ميغابايت"
        unitEn = "MB"
    case .gb:
        unitAr = "غيغابايت"
        unitEn = "GB"
    }
    return engine.localizeDigits(language: language, text: "\(formatted.value) \(language == .ar ? unitAr : unitEn)")
}

// MARK: - Centered Hero Circle & Action Buttons (`downloads.tsx`, `playlists.tsx`, `LovedHeader.tsx`, `uploads.tsx`)

public struct CollectionHeroHeader<HeroGlyph: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let subtitle: String
    public let optionsMenuModel: OptionsMenuModel?
    public let onPhoneOptionsFallback: (() -> Void)?
    public let onPlayAll: (() -> Void)?
    public let onShuffle: (() -> Void)?
    public let actionsDisabled: Bool
    public let heroGlyph: () -> HeroGlyph

    public init(
        title: String,
        subtitle: String,
        optionsMenuModel: OptionsMenuModel? = nil,
        onPhoneOptionsFallback: (() -> Void)? = nil,
        onPlayAll: (() -> Void)? = nil,
        onShuffle: (() -> Void)? = nil,
        actionsDisabled: Bool = false,
        @ViewBuilder heroGlyph: @escaping () -> HeroGlyph
    ) {
        self.title = title
        self.subtitle = subtitle
        self.optionsMenuModel = optionsMenuModel
        self.onPhoneOptionsFallback = onPhoneOptionsFallback
        self.onPlayAll = onPlayAll
        self.onShuffle = onShuffle
        self.actionsDisabled = actionsDisabled
        self.heroGlyph = heroGlyph
    }

    public var body: some View {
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
                    .bayaanTextStyle(size: BayaanScale.ms(17), weight: .bold, language: language, tracking: -0.3)
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, BayaanScale.ms(8))

                Text(subtitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, BayaanScale.ms(8))
            }
            .padding(.top, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(10))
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
                        .disabled(actionsDisabled)
                        .opacity(actionsDisabled ? 0.4 : 1.0)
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
    public let accessibilityId: String?
    public let action: () -> Void

    public init(
        title: String,
        systemImage: String = "plus",
        accessibilityId: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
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
                if systemImage == "plus" {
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
    public let ignoresSafeArea: Bool
    public let action: (() -> Void)?
    public let glyph: () -> Glyph

    public init(
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        actionSystemImage: String = "plus",
        ignoresSafeArea: Bool = true,
        action: (() -> Void)? = nil,
        @ViewBuilder glyph: @escaping () -> Glyph
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.actionSystemImage = actionSystemImage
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
                        if actionSystemImage == "plus" {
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

// MARK: - Bundled `surahInfo.json` Essay Loader (`data/surahInfo.json`)

private final class CollectionSurahInfoCatalog: @unchecked Sendable {
    struct Entry: Decodable {
        let surahNumber: UInt16
        let surahName: String
        let text: String
        let shortText: String?

        enum CodingKeys: String, CodingKey {
            case surahNumber = "surah_number"
            case surahName = "surah_name"
            case text
            case shortText = "short_text"
        }
    }

    static let shared = CollectionSurahInfoCatalog()

    private let lock = NSLock()
    private var loaded = false
    private var entriesById: [UInt16: Entry] = [:]

    func entry(for surahId: UInt16) -> Entry? {
        lock.lock()
        let alreadyLoaded = loaded
        lock.unlock()
        if !alreadyLoaded {
            loadFromDisk()
        }
        lock.lock()
        defer { lock.unlock() }
        return entriesById[surahId]
    }

    private func loadFromDisk() {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let bundleRes = Bundle.main.resourceURL {
            candidates.append(bundleRes.appendingPathComponent("bayaan_data/data/surahInfo.json"))
            candidates.append(bundleRes.appendingPathComponent("surahInfo.json"))
        }
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSupport.appendingPathComponent("Bayaan/bayaan_data/data/surahInfo.json"))
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("assets-linked/catalogs/surahInfo.json"))
        candidates.append(cwd.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data/data/surahInfo.json"))

        var parsed: [UInt16: Entry] = [:]
        for url in candidates where fm.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let rawMap = try? JSONDecoder().decode([String: Entry].self, from: data)
            {
                for (k, v) in rawMap {
                    if let num = UInt16(k) {
                        parsed[num] = v
                    } else {
                        parsed[v.surahNumber] = v
                    }
                }
                break
            }
        }

        lock.lock()
        if !loaded {
            entriesById = parsed
            loaded = true
        }
        lock.unlock()
    }

    static func parseEssayBlocks(html: String) -> [TafseerTextBlock] {
        let withListMarkers = html
            .replacingOccurrences(of: "<li[^>]*>", with: "\n• ", options: .regularExpression)
            .replacingOccurrences(of: "</li>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        return TafseerTextFormatter.parseBlocks(withListMarkers)
    }
}

// MARK: - Learn About Surah Info Sheet (`SurahInfoModal` Parity across Collection Track Menus)

public struct CollectionSurahInfoSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let surah: SurahMeta
    public let onOpenInMushaf: ((VerseKey) -> Void)?

    public init(surah: SurahMeta, onOpenInMushaf: ((VerseKey) -> Void)? = nil) {
        self.surah = surah
        self.onOpenInMushaf = onOpenInMushaf
    }

    private var essayBlocks: [TafseerTextBlock] {
        guard let entry = CollectionSurahInfoCatalog.shared.entry(for: surah.id),
              !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return []
        }
        return CollectionSurahInfoCatalog.parseEssayBlocks(html: entry.text)
    }

    public var body: some View {
        let blocks = essayBlocks
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: blocks.isEmpty ? 0.56 : 0.78
        ) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(16)) {
                    HStack {
                        Text("\(surah.id). \(language == .ar ? surah.nameArabic : surah.name)")
                            .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                                .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                                .background(theme.text.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: BayaanScale.ms(10)) {
                        statCard(title: language == .ar ? "الآيات" : "Verses", value: "\(surah.versesCount)")
                        statCard(
                            title: language == .ar ? "النزول" : "Revelation",
                            value: surah.revelationPlace == .makkah
                                ? (language == .ar ? "مكية" : "Makkan")
                                : (language == .ar ? "مدنية" : "Madinan")
                        )
                        statCard(
                            title: language == .ar ? "الترتيب" : "Order",
                            value: "#\(surah.revelationOrder)"
                        )
                    }

                    VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                        Text(surah.nameArabic)
                            .font(MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(28)))
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity, alignment: .center)

                        if language != .ar && !surah.translatedNameEnglish.isEmpty {
                            Text(surah.translatedNameEnglish)
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.bottom, BayaanScale.ms(4))
                        }

                        if blocks.isEmpty {
                            Text(
                                language == .ar
                                    ? "سورة \(surah.nameArabic) هي السورة رقم \(surah.id) في القرآن الكريم، وتبدأ في الصفحة \(surah.startPage) من المصحف في الجزء \(surah.juzStart)، وعدد آياتها \(surah.versesCount) آية."
                                    : "\(surah.name) (\(surah.translatedNameEnglish)) is Surah \(surah.id) of the Noble Quran, beginning on Mushaf page \(surah.startPage) in Juz \(surah.juzStart) and spanning \(surah.versesCount) verses."
                            )
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                                .foregroundStyle(theme.text)
                                .lineSpacing(4)
                        } else {
                            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                                switch block {
                                case let .heading(headingText):
                                    Text(headingText)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                                        .foregroundStyle(theme.text)
                                        .padding(.top, BayaanScale.ms(6))
                                case let .quranQuote(quoteText):
                                    Text(quoteText)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language).italic())
                                        .foregroundStyle(theme.textSecondary)
                                        .lineSpacing(5)
                                        .padding(.leading, BayaanScale.ms(10))
                                        .overlay(alignment: .leading) {
                                            Rectangle()
                                                .fill(theme.text.opacity(0.20))
                                                .frame(width: 2)
                                        }
                                case let .paragraph(paragraphText):
                                    Text(paragraphText)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                                        .foregroundStyle(theme.text)
                                        .lineSpacing(5)
                                }
                            }
                        }
                    }
                    .padding(BayaanScale.ms(16))
                    .background(theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous))

                    if let onOpenInMushaf {
                        Button {
                            dismiss()
                            onOpenInMushaf(VerseKey(surah: surah.id, ayah: 1))
                        } label: {
                            Text(language == .ar ? "قراءة في المصحف" : "Read \(surah.name) in Mushaf")
                                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .bold, language: language))
                                .foregroundStyle(theme.background)
                                .frame(maxWidth: .infinity)
                                .frame(height: BayaanScale.ms(48))
                                .background(theme.text, in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
                        }
                        .buttonStyle(BayaanPressScaleStyle())
                        .accessibilityIdentifier("collection_surah_info_read_button")
                    }
                }
                .padding(BayaanScale.ms(20))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_surah_info_sheet")
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(spacing: BayaanScale.ms(4)) {
            Text(value)
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                .foregroundStyle(theme.text)
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(10))
        .background(theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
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

    @State private var decodedImage: BayaanPlatformImage?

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
        self._decodedImage = State(
            initialValue: BayaanAssetResolver.shared.cachedReciterPortrait(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: px
            )
        )
    }

    public var body: some View {
        let px = max(120, Int(size * 3))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let localImage = decodedImage ?? BayaanAssetResolver.shared.cachedReciterPortrait(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: px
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
            } else if let raw = imageUrl, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .background(theme.card)
        .clipShape(shape)
        .task(id: "\(reciterId ?? "")|\(name)") {
            if decodedImage == nil {
                decodedImage = await BayaanAssetResolver.shared.loadReciterPortraitAsync(
                    slug: slug,
                    id: reciterId,
                    name: name,
                    maxPixelSize: px
                )
            }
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

// MARK: - Production `TrackItem` Row (`components/TrackItem.tsx` 1:1)

public struct CollectionTrackRow: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterSlug: String?
    public let reciterName: String
    public let reciterImageUrl: String?
    public let rewayatLabel: String?
    public let isDownloaded: Bool
    public let isCurrentTrack: Bool
    public let optionsMenuModel: OptionsMenuModel?
    public let onPhoneOptionsFallback: (() -> Void)?
    public let accessibilityId: String?
    public let onPress: () -> Void

    public init(
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterSlug: String? = nil,
        reciterName: String,
        reciterImageUrl: String? = nil,
        rewayatLabel: String? = nil,
        isDownloaded: Bool = false,
        isCurrentTrack: Bool = false,
        optionsMenuModel: OptionsMenuModel? = nil,
        onPhoneOptionsFallback: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterSlug = reciterSlug
        self.reciterName = reciterName
        self.reciterImageUrl = reciterImageUrl
        self.rewayatLabel = rewayatLabel
        self.isDownloaded = isDownloaded
        self.isCurrentTrack = isCurrentTrack
        self.optionsMenuModel = optionsMenuModel
        self.onPhoneOptionsFallback = onPhoneOptionsFallback
        self.accessibilityId = accessibilityId
        self.onPress = onPress
    }

    private var showInlineGlyph: Bool {
        language != .ar
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button {
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                onPress()
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    CollectionReciterImageView(
                        reciterId: reciterId,
                        slug: reciterSlug,
                        name: reciterName,
                        imageUrl: reciterImageUrl,
                        size: BayaanScale.ms(50),
                        cornerRadius: BayaanScale.ms(10),
                        placeholderIconSize: BayaanScale.ms(20)
                    )

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        HStack(spacing: BayaanScale.ms(6)) {
                            Text("\(surahId). \(surahName)")
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                                .lineLimit(1)

                            if showInlineGlyph {
                                Text(BayaanSurahCalligraphy.glyph(for: surahId))
                                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(16)))
                                    .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                                    .lineLimit(1)
                            }
                        }

                        HStack(spacing: BayaanScale.ms(4)) {
                            if isDownloaded {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: BayaanScale.ms(12)))
                                    .foregroundStyle(theme.textSecondary)
                            }
                            Text(reciterName)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                        }

                        if let rewayatLabel, !rewayatLabel.isEmpty {
                            Text(rewayatLabel)
                                .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary.opacity(0.85))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .padding(.vertical, BayaanScale.ms(8))
                .padding(.leading, BayaanScale.ms(18))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let optionsMenuModel {
                OptionsMenuView(
                    model: optionsMenuModel,
                    trigger: .tap,
                    accessibilityLabel: language == .ar ? "خيارات إضافية" : "More options",
                    accessibilityIdentifier: accessibilityId.map { "\($0)_options" },
                    onPhoneFallback: onPhoneOptionsFallback
                ) {
                    Image(systemName: isCurrentTrack ? "waveform" : "ellipsis")
                        .font(.system(size: BayaanScale.ms(16), weight: .medium))
                        .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                        .frame(width: BayaanScale.ms(52), height: BayaanScale.ms(50))
                        .contentShape(Rectangle())
                }
                .padding(.trailing, BayaanScale.ms(6))
            }
        }
        .background(theme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityId ?? "collection_track_row_\(surahId)")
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

// MARK: - Rewayah Short Label Formatter (`utils/rewayahLabels.ts`)

public func collectionRewayahShortLabel(
    _ rewayah: RewayahId,
    language: LanguageCode = .en,
    engine: (any BayaanEngineProtocol)? = nil
) -> String {
    let key: String
    let en: String
    let ar: String
    switch rewayah {
    case .hafs:
        key = "content:rewayah.short.hafs"
        en = "Hafs"
        ar = "حفص"
    case .warsh:
        key = "content:rewayah.short.warsh"
        en = "Warsh"
        ar = "ورش"
    case .qalun:
        key = "content:rewayah.short.qalun"
        en = "Qalun"
        ar = "قالون"
    case .shubah:
        key = "content:rewayah.short.shubah"
        en = "Shu'bah"
        ar = "شعبة"
    case .duri:
        key = "content:rewayah.short.al-duri-abi-amr"
        en = "Al-Duri (Abu Amr)"
        ar = "الدوري (أبو عمرو)"
    case .susi:
        key = "content:rewayah.short.al-susi"
        en = "Al-Susi"
        ar = "السوسي"
    case .bazzi:
        key = "content:rewayah.short.al-bazzi"
        en = "Al-Bazzi"
        ar = "البزي"
    case .qunbul:
        key = "content:rewayah.short.qunbul"
        en = "Qunbul"
        ar = "قنبل"
    }
    return CollectionCategoryKind.tOpt(engine, key, language: language, en: en, ar: ar)
}

// MARK: - Duration Formatting Helper

public func collectionFormatDuration(
    seconds: UInt32,
    language: LanguageCode = .en,
    engine: (any BayaanEngineProtocol)? = nil
) -> String {
    let mins = seconds / 60
    if mins >= 60 {
        let h = mins / 60
        let m = mins % 60
        if m > 0 {
            if let engine {
                return CollectionCategoryKind.tWith(
                    engine,
                    "collection:systemPlaylist.durationHoursMinutes",
                    params: [
                        TranslationParam(key: "hours", value: "\(h)"),
                        TranslationParam(key: "minutes", value: "\(m)"),
                    ],
                    fallback: "\(h)h \(m)m",
                    arFallback: "\(h) س \(m) د",
                    language: language
                )
            }
            return language == .ar ? "\(h) س \(m) د" : "\(h)h \(m)m"
        }
        if let engine {
            return CollectionCategoryKind.tWith(
                engine,
                "collection:systemPlaylist.durationHours",
                params: [TranslationParam(key: "hours", value: "\(h)")],
                fallback: "\(h)h",
                arFallback: "\(h) س",
                language: language
            )
        }
        return language == .ar ? "\(h) س" : "\(h)h"
    }
    let clampedMins = max(1, mins)
    if let engine {
        return CollectionCategoryKind.tWith(
            engine,
            "collection:systemPlaylist.durationMinutes",
            params: [TranslationParam(key: "minutes", value: "\(clampedMins)")],
            fallback: "\(clampedMins)m",
            arFallback: "\(clampedMins) د",
            language: language
        )
    }
    return language == .ar ? "\(clampedMins) د" : "\(clampedMins)m"
}

public func collectionFormatDurationMs(
    _ ms: UInt64?,
    language: LanguageCode = .en,
    engine: (any BayaanEngineProtocol)? = nil
) -> String? {
    guard let ms, ms > 0 else { return nil }
    let totalSec = Int(ms / 1000)
    let hours = totalSec / 3600
    let mins = (totalSec % 3600) / 60
    let secs = totalSec % 60
    let formatted: String = if hours > 0 {
        String(format: "%d:%02d:%02d", hours, mins, secs)
    } else {
        String(format: "%d:%02d", mins, secs)
    }
    if let engine {
        return engine.localizeDigits(language: language, text: formatted)
    }
    return formatted
}
