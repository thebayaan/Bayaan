import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import os
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - SwiftUI Wrapper (Loading / Exact Offline Retry Placeholder / 120 Hz QCF Canvas)

/// Native SwiftUI QCF 1440 (`qcf_v2`) page host matching `origin/develop` `QCFPage.tsx` 1:1:
/// - Off-main-thread font download + Rust `ttf-parser` layout + CoreText glyph preparation.
/// - Zero silent fallback to `DigitalKhattFont.otf` on Hafs QCF pages when offline.
/// - Exact offline / error placeholder (`reader:mushaf.pageLoadFailed` + `"Try Again"` button).
/// - Exact `origin/develop` single-tap & 400ms long-press + forward drag gestures.
public struct QCFPageView: View {
    @Environment(\.bayaanLanguage) private var language

    public let model: QCFPageRenderModel
    public let dataSource: (any MushafStudyDataSource)?
    public let downloadExecutor: BayaanDownloadExecutor?
    public let onToggleImmersive: () -> Void
    public let onTapRecitationMark: (RecitationMistakeSelection) -> Void
    public let onDragSelectStart: (UInt32, VerseKey) -> Bool
    public let onDragSelectUpdate: (UInt32, VerseKey) -> Void
    public let onDragSelectEnd: () -> Void
    public let onDragSelectCancel: () -> Void
    public let engine: (any BayaanEngineProtocol)?

    private nonisolated static let logger = Logger(subsystem: "com.bayaan.app", category: "QCFPage")

    @State private var snapshot: QCFPreparedPageSnapshot?
    @State private var loadFailed: Bool = false
    @State private var isLoading: Bool = true
    @State private var retryNonce: Int = 0
    @State private var lastMeasuredSize: CGSize = .zero

    public init(
        model: QCFPageRenderModel,
        dataSource: (any MushafStudyDataSource)?,
        downloadExecutor: BayaanDownloadExecutor?,
        onToggleImmersive: @escaping () -> Void,
        onTapRecitationMark: @escaping (RecitationMistakeSelection) -> Void = { _ in },
        onDragSelectStart: @escaping (UInt32, VerseKey) -> Bool,
        onDragSelectUpdate: @escaping (UInt32, VerseKey) -> Void,
        onDragSelectEnd: @escaping () -> Void,
        onDragSelectCancel: @escaping () -> Void = {},
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.model = model
        self.dataSource = dataSource
        self.downloadExecutor = downloadExecutor
        self.onToggleImmersive = onToggleImmersive
        self.onTapRecitationMark = onTapRecitationMark
        self.onDragSelectStart = onDragSelectStart
        self.onDragSelectUpdate = onDragSelectUpdate
        self.onDragSelectEnd = onDragSelectEnd
        self.onDragSelectCancel = onDragSelectCancel
        self.engine = engine
    }

    private var activeLanguage: LanguageCode {
        engine?.currentLanguage() ?? language
    }

    private var isRTL: Bool {
        engine?.isLanguageRTL(activeLanguage) ?? activeLanguage.isRTL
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

    private struct PreparationTrigger: Equatable {
        let pageNumber: UInt16
        let variant: QcfFontVariantKind
        let needsMono: Bool
        let widthInt: Int
        let heightInt: Int
        let padTopInt: Int
        let padBottomInt: Int
        let padHInt: Int
        let marginLeftInt: Int
        let centerOpeningPages: Bool
        let retryNonce: Int
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let trigger = PreparationTrigger(
                pageNumber: model.pageNumber,
                variant: model.primaryVariant,
                needsMono: model.needsMonoOverrideFont,
                widthInt: Int(size.width.rounded()),
                heightInt: Int(size.height.rounded()),
                padTopInt: Int(model.pagePaddingTop.rounded()),
                padBottomInt: Int(model.pagePaddingBottom.rounded()),
                padHInt: Int(model.pagePaddingHorizontal.rounded()),
                marginLeftInt: Int(model.contentMarginLeft.rounded()),
                centerOpeningPages: model.centerOpeningPages,
                retryNonce: retryNonce
            )

            ZStack {
                if model.drawsBackground {
                    model.themeSpec.background
                }

                #if os(iOS)
                if let snapshot, snapshot.pageNumber == model.pageNumber {
                    QCFCanvasRepresentable(
                        snapshot: snapshot,
                        model: model,
                        onToggleImmersive: onToggleImmersive,
                        onTapRecitationMark: onTapRecitationMark,
                        onDragSelectStart: onDragSelectStart,
                        onDragSelectUpdate: onDragSelectUpdate,
                        onDragSelectEnd: onDragSelectEnd,
                        onDragSelectCancel: onDragSelectCancel
                    )
                    .frame(width: size.width, height: size.height)
                    .accessibilityIdentifier("qcf_page_canvas_\(model.pageNumber)")
                } else if loadFailed {
                    offlineRetryPlaceholder()
                        .accessibilityIdentifier("qcf_page_offline_\(model.pageNumber)")
                } else {
                    let pageDigits = MushafMetadata.localizedDigits(Int(model.pageNumber), language: activeLanguage)
                    let loadingLabel = t(
                        "common:labels.pageNumber",
                        params: [TranslationParam(key: "number", value: "\(model.pageNumber)")],
                        fallbackEn: "Page \(model.pageNumber)",
                        fallbackAr: "صفحة \(pageDigits)"
                    )
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(model.themeSpec.accent)
                        Text(loadingLabel)
                            .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                            .foregroundStyle(model.themeSpec.textSecondary.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onToggleImmersive()
                    }
                    .accessibilityIdentifier("qcf_page_loading_\(model.pageNumber)")
                }
                #else
                offlineRetryPlaceholder()
                #endif
            }
            .task(id: trigger) {
                guard size.width >= 32, size.height >= 32 else { return }
                await loadSnapshotOffMain(size: size)
            }
        }
    }

    @ViewBuilder
    private func offlineRetryPlaceholder() -> some View {
        let theme = model.themeSpec
        let failedTitle = t(
            "reader:mushaf.pageLoadFailed",
            fallbackEn: "Unable to load this page.",
            fallbackAr: "تعذّر تحميل هذه الصفحة."
        )
        let tryAgainLabel = t(
            "common:actions.tryAgain",
            fallbackEn: "Try again",
            fallbackAr: "حاول مجددًا"
        )
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(theme.textSecondary.opacity(0.75))

            Text(failedTitle)
                .font(BayaanFont.ui(size: 16, weight: .semibold, language: activeLanguage))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                loadFailed = false
                isLoading = true
                retryNonce &+= 1
            } label: {
                Text(tryAgainLabel)
                    .font(BayaanFont.ui(size: 14, weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.background)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("qcf_retry_button")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .contentShape(Rectangle())
        .onTapGesture {
            onToggleImmersive()
        }
    }

    @MainActor
    private func loadSnapshotOffMain(size: CGSize) async {
        let key = QCFPreparedLayoutBuilder.cacheKey(
            pageNumber: model.pageNumber,
            variant: model.primaryVariant,
            needsMono: model.needsMonoOverrideFont,
            viewportSize: size,
            padTop: model.pagePaddingTop,
            padBottom: model.pagePaddingBottom,
            padH: model.pagePaddingHorizontal,
            marginLeft: model.contentMarginLeft,
            centerOpeningPages: model.centerOpeningPages
        )
        if let fastHit = QCFPreparedLayoutCache.shared.get(key) {
            snapshot = fastHit
            loadFailed = false
            isLoading = false
            return
        }

        isLoading = true
        loadFailed = false
        do {
            let built = try await QCFPreparedLayoutBuilder.prepareOffMain(
                pageNumber: model.pageNumber,
                variant: model.primaryVariant,
                needsMonoOverride: model.needsMonoOverrideFont,
                viewportSize: size,
                padTop: model.pagePaddingTop,
                padBottom: model.pagePaddingBottom,
                padH: model.pagePaddingHorizontal,
                marginLeft: model.contentMarginLeft,
                centerOpeningPages: model.centerOpeningPages,
                dataSource: dataSource,
                downloadExecutor: downloadExecutor
            )
            guard !Task.isCancelled else { return }
            snapshot = built
            loadFailed = false
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            snapshot = nil
            // The errors are English developer text: they are logged, not shown.
            Self.logger.error("QCF page \(model.pageNumber) did not load: \(error.localizedDescription)")
            loadFailed = true
            isLoading = false
        }
    }
}

// MARK: - 120 Hz CoreGraphics QCF Canvas (`ZERO` UniFFI / `ZERO` Measurement in `draw(_:)`)

#if os(iOS)
private struct QCFCanvasRepresentable: UIViewRepresentable {
    let snapshot: QCFPreparedPageSnapshot
    let model: QCFPageRenderModel
    let onToggleImmersive: () -> Void
    let onTapRecitationMark: (RecitationMistakeSelection) -> Void
    let onDragSelectStart: (UInt32, VerseKey) -> Bool
    let onDragSelectUpdate: (UInt32, VerseKey) -> Void
    let onDragSelectEnd: () -> Void
    let onDragSelectCancel: () -> Void

    func makeUIView(context: Context) -> QCFCanvasUIView {
        let view = QCFCanvasUIView()
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.isOpaque = model.drawsBackground
        view.onToggleImmersive = onToggleImmersive
        view.onTapRecitationMark = onTapRecitationMark
        view.onDragSelectStart = onDragSelectStart
        view.onDragSelectUpdate = onDragSelectUpdate
        view.onDragSelectEnd = onDragSelectEnd
        view.onDragSelectCancel = onDragSelectCancel
        view.apply(snapshot: snapshot, model: model)
        return view
    }

    func updateUIView(_ uiView: QCFCanvasUIView, context: Context) {
        uiView.onToggleImmersive = onToggleImmersive
        uiView.onTapRecitationMark = onTapRecitationMark
        uiView.onDragSelectStart = onDragSelectStart
        uiView.onDragSelectUpdate = onDragSelectUpdate
        uiView.onDragSelectEnd = onDragSelectEnd
        uiView.onDragSelectCancel = onDragSelectCancel
        if uiView.isOpaque != model.drawsBackground {
            uiView.isOpaque = model.drawsBackground
        }
        uiView.apply(snapshot: snapshot, model: model)
    }
}
#endif
