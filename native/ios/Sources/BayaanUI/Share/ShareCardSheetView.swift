import BayaanCoreModels
import CoreGraphics
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Inline Share Card Studio (`components/sheets/verse-actions/ShareContent.tsx`)

/// Inline Share Card Studio matching `origin/develop` `ShareContent.tsx` + `ShareCardPreview.tsx` 1:1:
/// - Strictly **2 themes** matching app light/dark (`#f4f3ec` light / `#050b10` dark) — zero aspect picker, zero theme picker.
/// - Dynamic-height preview rendered off-main-thread via [`StudioShareCardRenderer`] (backed by Rust `planStudioShareCardForRewayah`).
/// - Exactly 2 toggles: **Show Basmallah** (default `false`) and **Show Watermark** (default `true`).
/// - Exactly 3 stacked action buttons: **Share as Image** (1080px PNG via `UIActivityViewController`, zero `PHPhotoLibrary`),
///   **Share as Text**, and **Share Link** (`https://app.thebayaan.com/...`).
public struct InlineShareCardStudioView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.displayScale) private var displayScale

    public let input: StudioShareCardInput
    public let renderer: StudioShareCardRenderer
    public let digitalKhattFontFilename: String
    public let arabicFontURL: URL?
    public let watermarkText: String
    public let overrideIsDarkMode: Bool?
    public let onDone: (() -> Void)?

    @State private var showBasmallah: Bool = false
    @State private var showWatermark: Bool = true
    @State private var previewImage: CGImage?
    @State private var previewPixelSize: CGSize = .zero
    @State private var previewContainerWidthPt: CGFloat = 0
    @State private var isRenderingPreview: Bool = true
    @State private var renderFailed: Bool = false
    @State private var retryNonce: Int = 0
    @State private var isCapturing: Bool = false
    @State private var isPreparingText: Bool = false
    @State private var statusMessage: String?

    #if os(iOS)
    @State private var shareActivityItems: [Any] = []
    @State private var showActivitySheet: Bool = false
    @State private var dismissAfterShare: Bool = false
    #endif

    public init(
        input: StudioShareCardInput,
        engine: any BayaanEngineProtocol,
        digitalKhattFontFilename: String? = nil,
        arabicFontURL: URL? = nil,
        watermarkText: String = "made with Bayaan",
        overrideIsDarkMode: Bool? = nil,
        onDone: (() -> Void)? = nil
    ) {
        self.input = input
        self.renderer = StudioShareCardRenderer(engine: engine)
        self.digitalKhattFontFilename = digitalKhattFontFilename
            ?? input.digitalKhattFontFilename
            ?? engine.studioFontFilenameForRewayah(rewayah: input.rewayah, script: .madani1405)
        self.arabicFontURL = arabicFontURL
        self.watermarkText = watermarkText
        self.overrideIsDarkMode = overrideIsDarkMode
        self.onDone = onDone
    }

    private var effectiveIsDarkMode: Bool {
        overrideIsDarkMode ?? theme.isDarkMode
    }

    private var hasRenderableVerses: Bool {
        input.verses.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var effectiveWatermarkText: String {
        if watermarkText == "made with Bayaan" && language == .ar {
            return "صُنع باستخدام بيان"
        }
        return watermarkText
    }

    private struct PreviewRenderKey: Equatable {
        let verses: [StudioVerseEntryModel]
        let translation: String?
        let verseRefText: String
        let rewayah: RewayahId
        let rewayahShortLabel: String?
        let isDarkMode: Bool
        let showBasmallah: Bool
        let showWatermark: Bool
        let watermarkText: String
        let language: LanguageCode
        let digitalKhattFontFilename: String
        let arabicFontURL: URL?
        let containerWidthPt: Int
        let retryNonce: Int
    }

    private var renderKey: PreviewRenderKey {
        PreviewRenderKey(
            verses: input.verses,
            translation: input.translation,
            verseRefText: input.verseRefText,
            rewayah: input.rewayah,
            rewayahShortLabel: input.rewayahShortLabel,
            isDarkMode: effectiveIsDarkMode,
            showBasmallah: showBasmallah,
            showWatermark: showWatermark,
            watermarkText: effectiveWatermarkText,
            language: language,
            digitalKhattFontFilename: digitalKhattFontFilename,
            arabicFontURL: arabicFontURL,
            containerWidthPt: Int(previewContainerWidthPt.rounded()),
            retryNonce: retryNonce
        )
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                previewSection
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear {
                                    if geo.size.width > 40 {
                                        previewContainerWidthPt = geo.size.width
                                    }
                                }
                                .onChange(of: geo.size.width) { _, newW in
                                    if newW > 40 && abs(newW - previewContainerWidthPt) > 0.5 {
                                        previewContainerWidthPt = newW
                                    }
                                }
                        }
                    )
                    .padding(.horizontal, BayaanScale.ms(4))
                    .padding(.bottom, BayaanScale.ms(4))

                togglesSection

                actionsSection

                if let statusMessage {
                    Text(statusMessage)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, BayaanScale.ms(10))
                        .accessibilityIdentifier("share_status_message")
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(24))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inline_share_card_studio")
        .task(id: renderKey) {
            await refreshPreview()
        }
        #if os(iOS)
        .sheet(isPresented: $showActivitySheet, onDismiss: {
            if dismissAfterShare {
                dismissAfterShare = false
                onDone?()
            }
        }) {
            ShareActivitySheet(items: shareActivityItems)
        }
        #endif
    }

    // MARK: - Live Dynamic-Height Preview (`ShareContent.tsx:310-364`)

    @ViewBuilder
    private var previewSection: some View {
        VStack(alignment: .center, spacing: 0) {
            if let cgImage = previewImage, !renderFailed {
                let effectiveScale = max(displayScale, 1.0)
                let imageWidthPt = CGFloat(cgImage.width) / effectiveScale
                let isExactNativeFit = previewContainerWidthPt > 40
                    && abs(imageWidthPt - previewContainerWidthPt) <= 1.5
                if isExactNativeFit {
                    platformImage(cgImage)
                        .accessibilityLabel(
                            language == .ar
                                ? "معاينة بطاقة المشاركة لـ \(input.verseRefText)"
                                : "Share card preview for \(input.verseRefText)"
                        )
                        .accessibilityIdentifier("share_card_preview_image")
                } else {
                    let aspectRatio: CGFloat = {
                        guard previewPixelSize.height > 0 else { return 1.0 }
                        return previewPixelSize.width / previewPixelSize.height
                    }()
                    platformImage(cgImage)
                        .resizable()
                        .scaledToFit()
                        .aspectRatio(aspectRatio, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(
                            language == .ar
                                ? "معاينة بطاقة المشاركة لـ \(input.verseRefText)"
                                : "Share card preview for \(input.verseRefText)"
                        )
                        .accessibilityIdentifier("share_card_preview_image")
                }
            } else {
                VStack(spacing: BayaanScale.ms(10)) {
                    if isRenderingPreview && hasRenderableVerses {
                        ProgressView()
                            .tint(theme.textSecondary)
                        Text(language == .ar ? "جاري تجهيز البطاقة..." : "Preparing share card...")
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                            .foregroundStyle(theme.text.opacity(0.6))
                            .multilineTextAlignment(.center)
                    } else if !hasRenderableVerses {
                        Text(language == .ar ? "لا يوجد نص لمشاركته" : "No verse text available to share.")
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                            .foregroundStyle(theme.text.opacity(0.6))
                            .multilineTextAlignment(.center)
                    } else {
                        Text(language == .ar ? "تعذر إنشاء البطاقة" : "Could not render the share card.")
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                            .foregroundStyle(theme.text.opacity(0.6))
                            .multilineTextAlignment(.center)

                        Button {
                            retryNonce += 1
                        } label: {
                            Text(language == .ar ? "حاول مجدداً" : "Try Again")
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(theme.text)
                                .padding(.horizontal, BayaanScale.ms(14))
                                .padding(.vertical, BayaanScale.vs(6))
                                .background(
                                    theme.text.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("share_card_retry_button")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: BayaanScale.vs(140))
                .padding(.horizontal, BayaanScale.ms(16))
                .background(
                    theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share_card_preview")
    }

    // MARK: - Exactly 2 Toggles (`ShareContent.tsx:387-403`)

    private var togglesSection: some View {
        VStack(spacing: 0) {
            toggleRow(
                title: language == .ar ? "إظهار البسملة" : "Show Basmallah",
                isOn: $showBasmallah,
                identifier: "share_toggle_basmallah"
            )
            toggleRow(
                title: language == .ar ? "إظهار العلامة المائية" : "Show Watermark",
                isOn: $showWatermark,
                identifier: "share_toggle_watermark"
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share_card_toggles")
    }

    private func toggleRow(
        title: String,
        isOn: Binding<Bool>,
        identifier: String
    ) -> some View {
        HStack(spacing: BayaanScale.ms(12)) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                .foregroundStyle(theme.text)
            Spacer(minLength: BayaanScale.ms(8))
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(theme.text.opacity(0.65))
                .scaleEffect(0.80, anchor: .center)
                .accessibilityIdentifier(identifier)
        }
        .padding(.vertical, BayaanScale.vs(10))
        .padding(.horizontal, BayaanScale.ms(2))
        .padding(.bottom, BayaanScale.ms(4))
    }

    // MARK: - Exactly 3 Stacked Action Buttons (`ShareContent.tsx:407-463`)

    private var actionsSection: some View {
        VStack(spacing: BayaanScale.ms(10)) {
            // 1. Primary: Share as Image (1080px PNG via UIActivityViewController, zero PHPhotoLibrary)
            Button {
                Task { await handleShareAsImage() }
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    if isCapturing {
                        ProgressView()
                            .tint(theme.text)
                            .scaleEffect(0.85)
                    } else {
                        BayaanExtendedIconView(
                            .featherImage,
                            size: BayaanScale.ms(16),
                            color: theme.text
                        )
                    }
                    Text(language == .ar ? "مشاركة كصورة" : "Share as Image")
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.vs(13) + 1)
                .background(
                    theme.text.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.10), lineWidth: 1)
                )
                .opacity((isCapturing || !hasRenderableVerses) ? 0.6 : 1.0)
            }
            .buttonStyle(.plain)
            .disabled(isCapturing || !hasRenderableVerses)
            .accessibilityIdentifier("share_as_image_button")

            // 2. Secondary: Share as Text
            Button {
                Task { await handleShareAsText() }
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    if isPreparingText {
                        ProgressView()
                            .tint(theme.text)
                            .scaleEffect(0.85)
                    } else {
                        BayaanExtendedIconView(
                            .featherType,
                            size: BayaanScale.ms(16),
                            color: theme.text
                        )
                    }
                    Text(language == .ar ? "مشاركة كنص" : "Share as Text")
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text.opacity(0.7))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.vs(13) + 1)
                .background(
                    theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                )
                .opacity((isPreparingText || !hasRenderableVerses) ? 0.6 : 1.0)
            }
            .buttonStyle(.plain)
            .disabled(isPreparingText || !hasRenderableVerses)
            .accessibilityIdentifier("share_as_text_button")

            // 3. Secondary: Share Link (`https://app.thebayaan.com/...`)
            Button {
                handleShareLink()
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanExtendedIconView(
                        .featherLink,
                        size: BayaanScale.ms(16),
                        color: theme.text
                    )
                    Text(language == .ar ? "مشاركة الرابط" : "Share Link")
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text.opacity(0.7))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.vs(13) + 1)
                .background(
                    theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("share_link_button")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share_card_actions")
    }

    // MARK: - Rendering & Share Actions

    @MainActor
    private func refreshPreview() async {
        guard hasRenderableVerses else {
            previewImage = nil
            isRenderingPreview = false
            renderFailed = false
            return
        }
        // Wait for GeometryReader to report a real layout width before running the initial
        // CoreGraphics render so opening Share Card Studio renders once cleanly.
        guard previewContainerWidthPt > 40 else {
            isRenderingPreview = true
            return
        }
        isRenderingPreview = true
        renderFailed = false

        // Render preview at exact native pixel width (`round(previewWidthPt * displayScale)`)
        // to preserve 1:1 filigree & calligraphy crispness without bilinear resampling!
        let effectiveScale = Double(max(displayScale, 1.0))
        let targetPtWidth = Double(previewContainerWidthPt)
        let previewCanvasWidth = Float(max(320.0, (targetPtWidth * effectiveScale).rounded()))
        let options = StudioShareCardRenderOptions(
            canvasWidth: previewCanvasWidth,
            isDarkMode: effectiveIsDarkMode,
            showBasmallah: showBasmallah,
            showWatermark: showWatermark,
            watermarkText: effectiveWatermarkText,
            digitalKhattFontFilename: digitalKhattFontFilename,
            arabicFontURL: arabicFontURL
        )
        let cardInput = input
        let studioRenderer = renderer

        let rendered = await Task.detached(priority: .userInitiated) {
            studioRenderer.renderPlanAndCGImage(input: cardInput, options: options)
        }.value

        guard !Task.isCancelled else { return }
        if let result = rendered {
            previewImage = result.image
            previewPixelSize = CGSize(width: result.image.width, height: result.image.height)
            renderFailed = false
        } else {
            previewImage = nil
            renderFailed = true
        }
        isRenderingPreview = false
    }

    @MainActor
    private func handleShareAsImage() async {
        guard !isCapturing, hasRenderableVerses else { return }
        triggerLightHaptic()
        isCapturing = true
        statusMessage = nil
        defer { isCapturing = false }

        let cardInput = input
        let studioRenderer = renderer
        let dark = effectiveIsDarkMode
        let basm = showBasmallah
        let watermark = showWatermark
        let wmText = effectiveWatermarkText
        let dkFont = digitalKhattFontFilename
        let fontURL = arabicFontURL

        let exportedURL: URL? = await Task.detached(priority: .userInitiated) {
            studioRenderer.writeExportPNGToCache(
                input: cardInput,
                isDarkMode: dark,
                showBasmallah: basm,
                showWatermark: watermark,
                watermarkText: wmText,
                digitalKhattFontFilename: dkFont,
                arabicFontURL: fontURL
            )
        }.value

        guard let fileURL = exportedURL else {
            statusMessage = language == .ar ? "تعذر إنشاء صورة المشاركة" : "Could not export share image."
            return
        }

        #if os(iOS)
        dismissAfterShare = false
        shareActivityItems = [fileURL]
        showActivitySheet = true
        #else
        statusMessage = "Exported 1080px PNG to \(fileURL.lastPathComponent)"
        #endif
    }

    @MainActor
    private func handleShareAsText() async {
        guard !isPreparingText, hasRenderableVerses else { return }
        triggerLightHaptic()
        isPreparingText = true
        statusMessage = nil
        defer { isPreparingText = false }

        let verseTexts = input.verses.map(\.text)
        let message = renderer.engine.shareFormatAsTextMessage(
            verseTexts: verseTexts,
            translation: input.translation,
            verseRef: input.verseRefText,
            rewayahSlug: input.rewayah.rawValue,
            rewayahShortLabel: input.rewayahShortLabel
        )

        #if os(iOS)
        dismissAfterShare = true
        shareActivityItems = [message]
        showActivitySheet = true
        #else
        statusMessage = message
        onDone?()
        #endif
    }

    @MainActor
    private func handleShareLink() {
        triggerLightHaptic()
        statusMessage = nil

        let isLight = !effectiveIsDarkMode
        let rewayahSlug = input.rewayah.rawValue
        let engine = renderer.engine

        let urlString: String
        if let anchor = input.anchorKey,
           let anchorUrl = engine.shareAnchorUrl(anchorKey: anchor, isLightTheme: isLight, rewayah: rewayahSlug)
        {
            urlString = anchorUrl
        } else {
            urlString = engine.shareVerseUrl(
                surah: input.linkSurah,
                ayah: input.linkAyah,
                isLightTheme: isLight,
                rewayah: rewayahSlug
            )
        }

        #if os(iOS)
        // Exact `shareUtils.ts:130-131` iOS parity: share ONLY `[url]` (so iOS fetches rich preview without duplicating text).
        dismissAfterShare = true
        if let url = URL(string: urlString) {
            shareActivityItems = [url]
        } else {
            shareActivityItems = [urlString]
        }
        showActivitySheet = true
        #else
        statusMessage = urlString
        onDone?()
        #endif
    }

    private func triggerLightHaptic() {
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
    }

    private func platformImage(_ cgImage: CGImage) -> Image {
        let effectiveScale = max(displayScale, 1.0)
        #if os(iOS)
        return Image(uiImage: UIImage(cgImage: cgImage, scale: effectiveScale, orientation: .up))
        #elseif canImport(AppKit)
        return Image(
            nsImage: NSImage(
                cgImage: cgImage,
                size: NSSize(
                    width: CGFloat(cgImage.width) / effectiveScale,
                    height: CGFloat(cgImage.height) / effectiveScale
                )
            )
        )
        #endif
    }
}

// MARK: - Modal Sheet Wrapper (`ShareCardSheetView`)

/// Standalone modal sheet hosting [`InlineShareCardStudioView`].
/// Preserves the legacy `init(content:renderer:initialAspect:initialTheme:...)` initializer for
/// existing call sites (`BayaanRootView`, `BayaanAppMain`) while rendering strictly the 2-theme
/// (`#f4f3ec` light / `#050b10` dark) dynamic-height 1080px Share Card Studio.
public struct ShareCardSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let input: StudioShareCardInput
    public let engine: any BayaanEngineProtocol
    public let digitalKhattFontFilename: String
    public let arabicFontURL: URL?
    public let watermarkText: String
    public let onDone: (() -> Void)?

    public init(
        engine: any BayaanEngineProtocol,
        input: StudioShareCardInput,
        digitalKhattFontFilename: String? = nil,
        arabicFontURL: URL? = nil,
        watermarkText: String = "made with Bayaan",
        onDone: (() -> Void)? = nil
    ) {
        self.engine = engine
        self.input = input
        self.digitalKhattFontFilename = digitalKhattFontFilename
            ?? input.digitalKhattFontFilename
            ?? engine.studioFontFilenameForRewayah(rewayah: input.rewayah, script: .madani1405)
        self.arabicFontURL = arabicFontURL
        self.watermarkText = watermarkText
        self.onDone = onDone
    }

    /// Backwards-compatible initializer mapping `ShareCardContent` directly into the 2-theme Studio contract.
    public init(
        content: ShareCardContent,
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId = .hafs,
        watermarkText: String = "made with Bayaan",
        arabicFontURL: URL? = nil
    ) {
        let fontName = engine.studioFontFilenameForRewayah(rewayah: rewayah, script: .madani1405)
        self.engine = engine
        self.input = StudioShareCardInput(from: content, rewayah: rewayah, digitalKhattFontFilename: fontName)
        self.digitalKhattFontFilename = fontName
        self.arabicFontURL = arabicFontURL
        self.watermarkText = watermarkText
        self.onDone = nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: BayaanScale.ms(12)) {
                Text(language == .ar ? "مشاركة" : "Share")
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: BayaanScale.ms(14), weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                        .background(theme.text.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language == .ar ? "إغلاق" : "Close")
                .accessibilityIdentifier("share_sheet_close_button")
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.top, BayaanScale.ms(18))
            .padding(.bottom, BayaanScale.ms(10))

            InlineShareCardStudioView(
                input: input,
                engine: engine,
                digitalKhattFontFilename: digitalKhattFontFilename,
                arabicFontURL: arabicFontURL,
                watermarkText: watermarkText,
                onDone: {
                    onDone?()
                    dismiss()
                }
            )
        }
        .background(theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share_card_sheet")
    }
}

#if os(iOS)
private struct ShareActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
