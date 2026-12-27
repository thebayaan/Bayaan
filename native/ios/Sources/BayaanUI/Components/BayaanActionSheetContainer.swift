import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Production Edge-to-Edge Action Sheet Container (`AdaptiveActionSheet.tsx` 1:1)

/// Production 1:1 `origin/develop` `AdaptiveActionSheet` container:
/// - **iPhone**: edge-to-edge full width, flush bottom, top-only `@ms(20)` continuous corners,
///   optional `0.5pt Color(text).alpha(0.08)` top/side hairline border, `@ms(40) x 2.5pt`
///   `Color(text).alpha(0.30)` drag handle, exact intrinsic height hugging (capped at safe-area top),
///   `Color.black.opacity(0.30)` scrim, tap-backdrop & interactive drag-to-dismiss spring.
/// - **iPad**: centered `maxWidth: 560, maxHeight: 760, radius: 20` card matching `TabletSheet`.
public struct BayaanActionSheetContainer<Content: View>: View {
    private static var inlineOverlayCoordinateSpace: String { "bayaan_inline_sheet_overlay" }

    @State private var viewActions = BayaanViewActions()
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let backgroundColor: Color
    public let textColor: Color
    public let showDragIndicator: Bool
    public let showHairlineBorder: Bool
    public let fixedHeightFraction: CGFloat?
    public let maxHeightFraction: CGFloat?
    public let dismissAccessibilityIdentifier: String?
    public let isInHierarchy: Bool
    public let onDismiss: (() -> Void)?
    public let content: () -> Content

    @State private var isInsideSystemSheet: Bool
    @State private var isPresentedVisual: Bool
    @State private var isDismissingInline: Bool = false
    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingSheet: Bool = false
    @State private var dragGestureRejected: Bool = false
    @State private var measuredCardHeight: CGFloat = 0
    @State private var maximumSheetHeight: CGFloat?
    /// The height left over the keyboard, `nil` while there is none.
    @State private var heightAboveKeyboard: CGFloat?
    @State private var presentTask: Task<Void, Never>?
    @State private var dismissTask: Task<Void, Never>?

    public init(
        backgroundColor: Color,
        textColor: Color,
        showDragIndicator: Bool = true,
        showHairlineBorder: Bool = true,
        fixedHeightFraction: CGFloat? = nil,
        dismissAccessibilityIdentifier: String? = nil,
        onDismiss: (() -> Void)? = nil,
        maxHeightFraction: CGFloat? = nil,
        isInHierarchy: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.backgroundColor = backgroundColor
        self.textColor = textColor
        self.showDragIndicator = showDragIndicator
        self.showHairlineBorder = showHairlineBorder
        self.fixedHeightFraction = fixedHeightFraction
        self.maxHeightFraction = maxHeightFraction
        self.dismissAccessibilityIdentifier = dismissAccessibilityIdentifier
        self.isInHierarchy = isInHierarchy
        self.onDismiss = onDismiss
        self.content = content
        self._isInsideSystemSheet = State(initialValue: !isInHierarchy)
        self._isPresentedVisual = State(initialValue: !isInHierarchy)
    }

    private var isPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private var topRadius: CGFloat {
        BayaanScale.ms(20)
    }

    private var handleWidth: CGFloat {
        BayaanScale.ms(40)
    }

    private var inlinePresentAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.18)
            : .spring(response: 0.28, dampingFraction: 0.90)
    }

    private var inlineDismissAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.26, dampingFraction: 0.94)
    }

    private var inlineScrimOpacity: Double {
        guard !isInsideSystemSheet, isPresentedVisual else { return 0 }
        let denom = max(measuredCardHeight > 0 ? measuredCardHeight : 300.0, 220.0)
        let dragProgress = min(1.0, max(0.0, Double(dragOffset / denom)))
        return 0.30 * (1.0 - dragProgress)
    }

    private func invokeDismissCallback() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private func triggerDismiss() {
        if isInsideSystemSheet {
            invokeDismissCallback()
        } else {
            dismissInlineAnimated()
        }
    }

    private func dismissInlineAnimated() {
        guard !isDismissingInline else { return }
        isDismissingInline = true
        presentTask?.cancel()
        presentTask = nil

        withAnimation(inlineDismissAnimation) {
            isPresentedVisual = false
            dragOffset = 0
        }

        let delayMs: UInt64 = reduceMotion ? 170 : 250
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled else { return }
            invokeDismissCallback()
        }
    }

    private func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        let _ = { if #available(iOS 17.1, *) { Self._logChanges() } }()
        Group {
            if BayaanExperiment.has("plain") {
                VStack(spacing: 0) { content() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(backgroundColor.ignoresSafeArea())
            } else {
                viewBody
            }
        }
        .readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        let baseContent = Group {
            if isPad {
                tabletBody
            } else if !isInHierarchy && isInsideSystemSheet {
                systemSheetPhoneBody
            } else {
                phoneBody
            }
        }
        .onAppear {
            guard isInHierarchy, !isPresentedVisual, !isDismissingInline else { return }
            presentTask?.cancel()
            presentTask = Task { @MainActor in
                // Let frame 0 commit offscreen (scrim 0, card below bottom) before springing in
                // so inline sheets never exhibit a 1-frame scrim flash or pop-in.
                guard !Task.isCancelled, !isDismissingInline else { return }
                withAnimation(inlinePresentAnimation) {
                    isPresentedVisual = true
                }
            }
        }
        .onDisappear {
            presentTask?.cancel()
            presentTask = nil
            dismissTask?.cancel()
            dismissTask = nil
        }

        #if os(iOS)
        if isInHierarchy {
            // In-hierarchy overlay: NEVER mount system sheet detent host or system sheet chrome.
            baseContent
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) {
                    triggerDismiss()
                }
        } else {
            Group {
                if isPad {
                    baseContent
                        .presentationBackground(backgroundColor)
                        .presentationCornerRadius(20)
                        .modifier(BayaanFittedSheetSizingModifier())
                } else {
                    baseContent
                        .unlessExperiment("presentation") {
                            $0.presentationBackground(backgroundColor)
                                .presentationCornerRadius(topRadius)
                        }
                }
            }
            .unlessExperiment("presentation") { $0.presentationDragIndicator(.hidden) }
            .background {
                if !BayaanExperiment.has("host") {
                BayaanNativeSheetDetentHost(
                    isPad: isPad,
                    desiredHeight: desiredSheetHeight,
                    fixedHeightFraction: fixedHeightFraction,
                    maxHeightFraction: maxHeightFraction,
                    onDetectSystemSheet: { detected in
                        if isInsideSystemSheet != detected {
                            isInsideSystemSheet = detected
                        }
                    },
                    onMaximumHeightChange: { height in
                        maximumSheetHeight = height
                    }
                )
                .frame(width: 0, height: 0)
                }
            }
            .onAppear { if BayaanExperiment.has("host") { isInsideSystemSheet = true } }
        }
        #else
        baseContent
            .presentationDragIndicator(.hidden)
        #endif
    }

    /// Clean native system `.sheet` phone layout: renders ONLY the card content inside the
    /// custom-detent UIKit sheet (zero full-screen `.large()` wrapper, zero black/dark platter
    /// above the card). Dynamically measures intrinsic content height via `BayaanMaxHeightCapLayout`
    /// + `.fixedSize(horizontal: false, vertical: true)` so compact sheets hug tightly and expand
    /// smoothly when content grows (e.g. `WhichAyahSheetView` Listening -> Found Ayah).
    private var systemSheetPhoneBody: some View {
        let metrics = activeWindowMetrics(fallbackHeight: 844, fallbackBottomSafe: 34)
        let windowLimit = metrics.height - metrics.topSafe - metrics.bottomSafe - 16
        // Reading `maximumSheetHeight` also lays the card out again when the device rotates.
        let maxAllowedHeight = max(200, min(windowLimit, maximumSheetHeight ?? .infinity))
        let targetContentHeight: CGFloat? = fixedHeightFraction.map { fraction in
            min(maxAllowedHeight, max(160, metrics.height * fraction - metrics.bottomSafe))
        }
        let maxContentHeight: CGFloat = {
            if let targetContentHeight { return targetContentHeight }
            if let maxHeightFraction {
                return min(maxAllowedHeight, max(160, metrics.height * maxHeightFraction - metrics.bottomSafe))
            }
            return maxAllowedHeight
        }()
        // Over the keyboard a taller card would lose its header at the top, so its content scrolls instead.
        let shownContentHeight = min(maxContentHeight, max(120, heightAboveKeyboard ?? .infinity))

        let cardBody = VStack(spacing: 0) {
            if showDragIndicator {
                dragHandleView
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .top)

        return Group {
            if targetContentHeight != nil || BayaanExperiment.has("measured") {
                cardBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                BayaanMaxHeightCapLayout(maxHeight: shownContentHeight) {
                    cardBody
                }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { newHeight in
                    guard newHeight > 0 else { return }
                    // Cut short for the keyboard, so not the height the sheet should have.
                    if heightAboveKeyboard != nil, newHeight >= shownContentHeight - 0.5 { return }
                    let clamped = min(maxContentHeight, max(120, newHeight))
                    if abs(measuredCardHeight - clamped) > 0.5 {
                        measuredCardHeight = clamped
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .onGeometryChange(for: CGFloat?.self) { geo in
                    // The home indicator alone takes far less.
                    geo.safeAreaInsets.bottom > 100 ? geo.size.height : nil
                } action: { height in
                    heightAboveKeyboard = height
                }
            }
        }
        .background(backgroundColor.ignoresSafeArea())
    }

    private func activeWindowMetrics(fallbackHeight: CGFloat, fallbackBottomSafe: CGFloat) -> (height: CGFloat, topSafe: CGFloat, bottomSafe: CGFloat) {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        let h = keyWindow?.bounds.height ?? scene?.screen.bounds.height ?? fallbackHeight
        let insets = BayaanWindowInsets.shared
        let top = insets.top
        let bot = keyWindow != nil ? insets.bottom : fallbackBottomSafe
        return (h, top, bot)
        #else
        return (fallbackHeight, 0, fallbackBottomSafe)
        #endif
    }

    private var phoneBody: some View {
        GeometryReader { proxy in
            let bottomSafe = proxy.safeAreaInsets.bottom
            let fullHeight = proxy.size.height + bottomSafe
            let metrics = activeWindowMetrics(fallbackHeight: fullHeight, fallbackBottomSafe: bottomSafe)
            // Match `react-native-actions-sheet` (`drawUnderStatusBar = false`): max height reaches
            // right up to `window.safeAreaInsets.top` (e.g. y = 62pt / 186px on iPhone 16 Pro).
            let maxAllowedHeight = metrics.height > 0 ? max(1, metrics.height - metrics.topSafe) : fullHeight
            let targetHeight: CGFloat? = fixedHeightFraction.map { fraction in
                min(maxAllowedHeight, metrics.height * fraction)
            }
            let maxCardHeight: CGFloat = {
                if let targetHeight {
                    return targetHeight
                }
                if let maxHeightFraction {
                    return min(maxAllowedHeight, metrics.height * maxHeightFraction)
                }
                return maxAllowedHeight
            }()
            let effectiveCardHeight = targetHeight ?? (measuredCardHeight > 0 ? measuredCardHeight : maxCardHeight)
            let slideDistance = max(effectiveCardHeight + 16, 260)
            // System `.sheet`: zero custom offset — UIKit's UISheetPresentationController owns
            // interactive 120 Hz presentation/drag/dismiss physics with zero double-drag fighting.
            let cardOffsetY: CGFloat = isInsideSystemSheet
                ? 0
                : (isPresentedVisual ? max(0, dragOffset) : slideDistance)

            ZStack(alignment: .bottom) {
                Color.clear
                    .frame(width: proxy.size.width, height: fullHeight)
                    .background {
                        if !isInsideSystemSheet {
                            Color.black
                                .opacity(inlineScrimOpacity)
                                .ignoresSafeArea()
                        }
                    }
                    .contentShape(Rectangle())
                    .allowsHitTesting(!isDismissingInline)
                    .onTapGesture {
                        triggerDismiss()
                    }

                phoneCard(
                    targetHeight: targetHeight,
                    maxCardHeight: maxCardHeight,
                    bottomSafe: bottomSafe,
                    fullHeight: fullHeight,
                    effectiveCardHeight: effectiveCardHeight,
                    cardOffsetY: cardOffsetY
                )
            }
            .frame(width: proxy.size.width, height: fullHeight, alignment: .bottom)
            .coordinateSpace(name: Self.inlineOverlayCoordinateSpace)
        }
    }

    @ViewBuilder
    private func phoneCard(
        targetHeight: CGFloat?,
        maxCardHeight: CGFloat,
        bottomSafe: CGFloat,
        fullHeight: CGFloat,
        effectiveCardHeight: CGFloat,
        cardOffsetY: CGFloat
    ) -> some View {
        let baseCard = sizedPhoneCard(targetHeight: targetHeight, maxCardHeight: maxCardHeight) {
            VStack(spacing: 0) {
                if showDragIndicator {
                    dragHandleView
                }
                content()
                Color.clear
                    .frame(height: bottomSafe)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
        }
        .background(backgroundColor)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: topRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: topRadius,
                style: .continuous
            )
        )
        .overlay {
            if showHairlineBorder {
                BayaanSheetTopSideBorderShape(radius: topRadius)
                    .stroke(textColor.opacity(0.08), lineWidth: 0.5)
            }
        }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.height
        } action: { newHeight in
            guard !isInsideSystemSheet, newHeight > 0 else { return }
            if abs(measuredCardHeight - newHeight) > 0.5 {
                measuredCardHeight = newHeight
            }
        }

        if isInsideSystemSheet {
            // System `.sheet`: no custom DragGesture, no custom offset — pure 120 Hz UIKit sheet.
            baseCard
        } else {
            baseCard
                .simultaneousGesture(
                    inlineHeaderDragGesture(
                        fullHeight: fullHeight,
                        cardHeight: effectiveCardHeight
                    )
                )
                .offset(y: cardOffsetY)
        }
    }

    @ViewBuilder
    private func sizedPhoneCard<CardContent: View>(
        targetHeight: CGFloat?,
        maxCardHeight: CGFloat,
        @ViewBuilder card: () -> CardContent
    ) -> some View {
        if let targetHeight {
            card()
                .frame(height: targetHeight, alignment: .top)
        } else {
            BayaanMaxHeightCapLayout(maxHeight: maxCardHeight) {
                card()
            }
        }
    }

    private var desiredSheetHeight: CGFloat {
        isPad ? (tabletHeightLimits.target ?? measuredCardHeight) : measuredCardHeight
    }

    private var tabletHeightLimits: (target: CGFloat?, maximum: CGFloat) {
        let metrics = activeWindowMetrics(fallbackHeight: 760, fallbackBottomSafe: 0)
        let available = min(
            760,
            max(320, metrics.height - metrics.topSafe - metrics.bottomSafe - 48)
        )
        let target = fixedHeightFraction.map { fraction in
            min(available, max(240, metrics.height * fraction))
        }
        let maximum = maxHeightFraction.map { fraction in
            min(available, max(240, metrics.height * fraction))
        }
        return (target, maximum ?? available)
    }

    /// Reports the card's height before the form sheet limits it (see `BayaanMaxHeightCapLayout`).
    private var tabletHeightProbe: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.height
            } action: { newHeight in
                guard newHeight > 0, abs(measuredCardHeight - newHeight) > 0.5 else { return }
                measuredCardHeight = newHeight
            }
    }

    private var tabletBody: some View {
        let hostedInsideFormSheet = !isInHierarchy && isInsideSystemSheet
        let cardStack = VStack(spacing: 0) {
            if showDragIndicator {
                dragHandleView
            }
            content()
        }
        .frame(maxWidth: hostedInsideFormSheet ? .infinity : bayaanTabletSheetWidth)

        let limits = tabletHeightLimits
        let sizedCard = Group {
            if let tabletTargetHeight = limits.target {
                cardStack
                    .frame(idealHeight: tabletTargetHeight, maxHeight: tabletTargetHeight, alignment: .top)
            } else {
                BayaanMaxHeightCapLayout(maxHeight: limits.maximum) {
                    cardStack
                    tabletHeightProbe
                }
            }
        }

        let card = Group {
            if hostedInsideFormSheet {
                // UIKit's form-sheet platter already supplies the 20pt rounded chrome and elevation;
                // avoid applying a redundant outer 20pt rounded border inside the system platter.
                // The ideal width is what `presentationSizing(.fitted)` measures the card at.
                sizedCard
                    .frame(
                        idealWidth: bayaanTabletSheetWidth,
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .top
                    )
                    .background(backgroundColor.ignoresSafeArea())
            } else {
                sizedCard
                    .background(backgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        if showHairlineBorder {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(textColor.opacity(0.08), lineWidth: 0.5)
                        }
                    }
            }
        }

        return Group {
            if isInHierarchy {
                ZStack {
                    Color.black
                        .opacity(inlineScrimOpacity)
                        .ignoresSafeArea()
                        .allowsHitTesting(!isDismissingInline)
                        .onTapGesture {
                            triggerDismiss()
                        }

                    card
                        .opacity(isPresentedVisual ? 1 : 0)
                        .scaleEffect(isPresentedVisual ? 1 : 0.96)
                }
            } else {
                card
            }
        }
    }

    @ViewBuilder
    private var dragHandleView: some View {
        // AdaptiveActionSheet.tsx: paddingTop @ms(8) + indicator top/bottom margin 6pt -> handle at ~14.6pt
        let pill = Capsule()
            .fill(textColor.opacity(0.30))
            .frame(width: handleWidth, height: 2.5)
            .padding(.top, BayaanScale.ms(8) + 6)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())

        if let id = dismissAccessibilityIdentifier {
            Button {
                triggerDismiss()
            } label: {
                pill
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language == .ar ? "تم" : "Done")
            .accessibilityIdentifier(id)
        } else if isInHierarchy {
            // Not a `Button`: the card follows the finger, so a short drag would end as a tap on it.
            pill
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(
                    BayaanPlayerStudyL10n.t("common:actions.close", language: language, en: "Close", ar: "إغلاق")
                )
                .accessibilityAction {
                    triggerDismiss()
                }
        } else {
            pill
        }
    }

    /// Interactive rubber-band drag-to-dismiss (`>= 0`) exclusively for in-hierarchy / non-system
    /// overlays. Operates in the stationary overlay coordinate space so card offset changes never
    /// cause drag oscillation, and limits initiation to the drag handle + header band so nested
    /// `ScrollView` content scrolls unobstructed.
    private func inlineHeaderDragGesture(fullHeight: CGFloat, cardHeight: CGFloat) -> some Gesture {
        let headerZoneHeight: CGFloat = (showDragIndicator ? BayaanScale.ms(26) : 0) + BayaanScale.ms(64)
        let cardTopY = max(0, fullHeight - cardHeight)

        return DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.inlineOverlayCoordinateSpace))
            .onChanged { value in
                guard !isDismissingInline else { return }
                if !isDraggingSheet {
                    guard !dragGestureRejected else { return }
                    guard value.startLocation.y >= cardTopY - 8,
                          value.startLocation.y <= cardTopY + headerZoneHeight
                    else {
                        dragGestureRejected = true
                        return
                    }
                    let dx = abs(value.translation.width)
                    let dy = value.translation.height
                    if dx > 10 && dx > abs(dy) {
                        dragGestureRejected = true
                        return
                    }
                    if dy > 4 && abs(dy) >= dx {
                        isDraggingSheet = true
                    } else {
                        return
                    }
                }
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                let wasDragging = isDraggingSheet
                isDraggingSheet = false
                dragGestureRejected = false
                guard wasDragging, !isDismissingInline else { return }

                let dismissThreshold = min(120, max(72, cardHeight * 0.28))
                let shouldDismiss = value.translation.height > dismissThreshold
                    || value.predictedEndTranslation.height > max(180, dismissThreshold * 1.8)
                if shouldDismiss {
                    dismissInlineAnimated()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        dragOffset = 0
                    }
                }
            }
    }
}
