import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Saved Verse Card Pieces (`components/collection/CollectionVersePreview.tsx`)

/// Full Arabic text of a saved row in the user's Mushaf font. `text` is `nil` while its rewayah loads.
internal struct CollectionVerseTextPreview: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let text: String?
    /// Shown when the rewayah has no text for the verse.
    let fallbackLabel: String?
    let renderer: MushafRenderer
    let rewayahId: RewayahId

    /// The renderer chosen in the Mushaf settings.
    static func savedRenderer(engine: any BayaanEngineProtocol) -> MushafRenderer {
        guard let settings = try? engine.getAppSettings() else { return .dkV2 }
        return MushafRenderer.from(script: settings.mushafScript)
    }

    var body: some View {
        if let text, text.isEmpty {
            Text(fallbackLabel ?? "")
                .font(BayaanFont.ui(size: 14, weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Text(text ?? " ")
                .font(MushafFontLoader.shared.digitalKhattReadingFont(for: renderer, rewayah: rewayahId, size: 22))
                .dynamicTypeSize(.large) // fixed 22 pt, as the Skia preview
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .lineSpacing(8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

/// Verse number pill of a bookmark or note card; hidden while the number is not known yet.
private struct CollectionVersePill: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let label: String?

    var body: some View {
        if let label {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(6))
                .padding(.vertical, BayaanScale.ms(3))
                .background(
                    theme.textSecondary.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                )
        }
    }
}

/// Bookmark or note card. As in `BookmarkItem.tsx` and `NoteItem.tsx` the whole card opens on tap and
/// shows its options on long press; only the ••• button acts for itself.
struct CollectionSavedVerseCard<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let engine: any BayaanEngineProtocol
    let surahNumber: UInt16
    let surahName: String
    let rewayahId: RewayahId
    let verseLabel: String?
    let options: CollectionOptionsPayload
    let optionsIdentifier: String
    let onOpen: () -> Void
    let content: () -> Content

    @State private var didLongPress = false

    init(
        engine: any BayaanEngineProtocol,
        surahNumber: UInt16,
        surahName: String,
        rewayahId: RewayahId,
        verseLabel: String?,
        options: CollectionOptionsPayload,
        optionsIdentifier: String,
        onOpen: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.engine = engine
        self.surahNumber = surahNumber
        self.surahName = surahName
        self.rewayahId = rewayahId
        self.verseLabel = verseLabel
        self.options = options
        self.optionsIdentifier = optionsIdentifier
        self.onOpen = onOpen
        self.content = content
    }

    var body: some View {
        let accentColor = theme.textSecondary
        let menuModel = options.buildMenuModel()
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                pressZone(menuModel) { topBarLabel }
                    .accessibilityLabel(topBarAccessibilityLabel)
                optionsButton(menuModel)
            }
            .background(accentColor.opacity(0.05))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(accentColor.opacity(0.10))
                    .frame(height: 1)
            }

            pressZone(menuModel, label: content)
        }
        .background(theme.card)
        .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                .strokeBorder(accentColor.opacity(0.15), lineWidth: 1)
        )
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(6))
    }

    private var rewayahLabel: String? {
        rewayahId == .hafs ? nil : collectionRewayahShortLabel(rewayahId, language: language, engine: engine)
    }

    private var topBarAccessibilityLabel: String {
        [surahName, verseLabel, rewayahLabel].compactMap { $0 }.joined(separator: " ")
    }

    private var presentOptions: (() -> Void)? {
        guard let sheetCoordinator else { return nil }
        return { sheetCoordinator.present(.collectionOptions(payload: options)) }
    }

    /// Opens the card on tap and its options on long press.
    private func pressZone<ZoneLabel: View>(
        _ menuModel: OptionsMenuModel,
        @ViewBuilder label: @escaping () -> ZoneLabel
    ) -> some View {
        let usesNativeMenu = BayaanOptionsMenuPlatform.prefersNativeMenu(
            horizontalSizeClass: horizontalSizeClass,
            trigger: .longPress
        )
        return OptionsMenuView(
            model: menuModel,
            trigger: .longPress,
            onPhoneFallback: presentOptions
        ) {
            Button {
                guard !didLongPress else { return }
                onOpen()
            } label: {
                label()
                    .contentShape(Rectangle())
            }
            .buttonStyle(CollectionLongPressButtonStyle(didLongPress: $didLongPress))
        }
        // A button still fires when a long press ends; a native context menu cancels it by itself.
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.40).onEnded { _ in didLongPress = true },
            including: usesNativeMenu ? .subviews : .all
        )
    }

    /// Verse pill + optional non-Hafs rewayah pill + hairlines + SurahNames glyph.
    private var topBarLabel: some View {
        HStack(spacing: 0) {
            CollectionVersePill(label: verseLabel)
            if let rewayahLabel {
                rewayahPill(rewayahLabel)
            }
            hairline
            Text(BayaanSurahCalligraphy.glyph(for: surahNumber))
                .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(22)))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
            hairline
        }
        .padding(.vertical, BayaanScale.ms(10))
        .padding(.leading, BayaanScale.ms(14))
    }

    private var hairline: some View {
        Rectangle()
            .fill(theme.textSecondary.opacity(0.20))
            .frame(height: 1)
            .padding(.horizontal, BayaanScale.ms(10))
    }

    private func rewayahPill(_ label: String) -> some View {
        Text(label)
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, BayaanScale.ms(6))
            .padding(.vertical, BayaanScale.ms(3))
            .background(
                theme.textSecondary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
            )
            .padding(.leading, BayaanScale.ms(6))
    }

    private func optionsButton(_ menuModel: OptionsMenuModel) -> some View {
        OptionsMenuView(
            model: menuModel,
            trigger: .tap,
            accessibilityLabel: CollectionCategoryKind.t(
                engine,
                "home:surahItem.moreOptions",
                fallback: "More options",
                arFallback: "خيارات إضافية",
                language: language
            ),
            accessibilityIdentifier: optionsIdentifier,
            onPhoneFallback: presentOptions
        ) {
            Image(systemName: "ellipsis")
                .font(.system(size: BayaanScale.ms(16), weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(14))
                .contentShape(Rectangle())
        }
    }
}
