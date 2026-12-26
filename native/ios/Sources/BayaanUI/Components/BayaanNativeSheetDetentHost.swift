import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Native UIKit Dynamic Sheet Detent Host (Zero Private View Hacking)

#if os(iOS)
/// Configures the enclosing `UISheetPresentationController` exclusively via official public UIKit
/// APIs (`UISheetPresentationController.Detent.custom`, `preferredCornerRadius`,
/// `largestUndimmedDetentIdentifier`, `animateChanges { invalidateDetents() }`).
///
/// Replaces the legacy `.large()` transparent-platter hack that caused iOS 26/27 Liquid Glass
/// sheets to paint an opaque dark `#1C1C1E` rectangle above compact bottom sheets and black out
/// the status bar. Instead, UIKit itself sizes the sheet strictly to the card's measured or
/// fixed-fraction height, dims the underlying screen natively above the card, and runs native
/// 120 Hz interactive drag-to-dismiss and tap-outside-to-dismiss physics.
struct BayaanNativeSheetDetentHost: UIViewControllerRepresentable {
    let isPad: Bool
    let desiredHeight: CGFloat
    let fixedHeightFraction: CGFloat?
    let maxHeightFraction: CGFloat?
    let onDetectSystemSheet: (Bool) -> Void
    /// The tallest the sheet can be in the current orientation, whatever its content.
    let onMaximumHeightChange: (CGFloat) -> Void

    func makeUIViewController(context: Context) -> HostVC {
        let vc = HostVC()
        vc.isPad = isPad
        vc.desiredHeight = desiredHeight
        vc.fixedHeightFraction = fixedHeightFraction
        vc.maxHeightFraction = maxHeightFraction
        vc.onDetectSystemSheet = onDetectSystemSheet
        vc.onMaximumHeightChange = onMaximumHeightChange
        return vc
    }

    func updateUIViewController(_ uiViewController: HostVC, context: Context) {
        uiViewController.isPad = isPad
        uiViewController.desiredHeight = desiredHeight
        uiViewController.fixedHeightFraction = fixedHeightFraction
        uiViewController.maxHeightFraction = maxHeightFraction
        uiViewController.onDetectSystemSheet = onDetectSystemSheet
        uiViewController.onMaximumHeightChange = onMaximumHeightChange
        uiViewController.applyConfigurationIfNeeded(fromWillAppear: false)
    }

    final class HostVC: UIViewController {
        private static let fitDetentId = UISheetPresentationController.Detent.Identifier("bayaan.sheet.fit")

        var isPad: Bool = false
        var desiredHeight: CGFloat = 0
        var fixedHeightFraction: CGFloat?
        var maxHeightFraction: CGFloat?
        var onDetectSystemSheet: ((Bool) -> Void)?
        var onMaximumHeightChange: ((CGFloat) -> Void)?

        private var lastReportedSystemSheet: Bool?
        private weak var configuredHost: UIViewController?
        private var configuredIsPad: Bool?
        private var hasCompletedInitialAppear: Bool = false
        private var lastAppliedHeight: CGFloat = -1
        private var lastAppliedFixedFraction: CGFloat?
        private var lastAppliedMaxFraction: CGFloat?
        private var lastReportedMaximumHeight: CGFloat = -1

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil {
                resetConfiguredState()
            } else {
                applyConfigurationIfNeeded(fromWillAppear: false)
            }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            applyConfigurationIfNeeded(fromWillAppear: true)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            hasCompletedInitialAppear = true
            applyConfigurationIfNeeded(fromWillAppear: false, allowNegativeDetection: true)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            let host = findSheetHostingController() ?? configuredHost
            if host == nil
                || host?.isBeingDismissed == true
                || host?.presentingViewController == nil
                || parent == nil
            {
                resetConfiguredState()
            }
        }

        private func resetConfiguredState() {
            configuredHost = nil
            configuredIsPad = nil
            hasCompletedInitialAppear = false
            lastAppliedHeight = -1
            lastAppliedFixedFraction = nil
            lastAppliedMaxFraction = nil
            lastReportedMaximumHeight = -1
        }

        /// UIKit resolves the detent again after a rotation, which SwiftUI does not see.
        private func reportMaximumHeight(_ height: CGFloat) {
            guard height > 0, abs(height - lastReportedMaximumHeight) > 0.5 else { return }
            lastReportedMaximumHeight = height
            DispatchQueue.main.async { [weak self] in
                self?.onMaximumHeightChange?(height)
            }
        }

        private func findSheetHostingController() -> UIViewController? {
            var cursor: UIViewController? = self
            while let current = cursor {
                if let sheet = current.sheetPresentationController,
                   current.presentingViewController != nil
                {
                    _ = sheet
                    return current
                }
                cursor = current.parent
            }
            return nil
        }

        private func resolvedCustomDetentHeight(context: any UISheetPresentationControllerDetentResolutionContext) -> CGFloat {
            let maxVal = context.maximumDetentValue
            reportMaximumHeight(maxVal)
            let winBoundsH = view.window?.bounds.height ?? (maxVal + 80)
            let botSafe = view.window?.safeAreaInsets.bottom ?? 0

            if let frac = fixedHeightFraction {
                let target = max(160, winBoundsH * frac - botSafe)
                return min(maxVal, target)
            }

            let cap: CGFloat = {
                if let maxFrac = maxHeightFraction {
                    let maxTarget = max(160, winBoundsH * maxFrac - botSafe)
                    return min(maxVal, maxTarget)
                }
                return maxVal
            }()

            if desiredHeight > 0 {
                return min(cap, max(120, desiredHeight))
            }
            return min(cap, 340)
        }

        func applyConfigurationIfNeeded(
            fromWillAppear: Bool = false,
            allowNegativeDetection: Bool = false
        ) {
            let hostingVC = findSheetHostingController()
            let hasSystemSheet = hostingVC != nil
            // Never emit `false` from `didMove(toParent:)` / `updateUIViewController` / `viewWillAppear`
            // before UIKit attaches `presentingViewController` — emitting premature `false` flips
            // `isInsideSystemSheet` (`true -> false -> true`) and destroys child `@State` twice.
            // Only confirm absence of a system sheet once `viewDidAppear` has run.
            if hasSystemSheet {
                if lastReportedSystemSheet != true {
                    lastReportedSystemSheet = true
                    DispatchQueue.main.async { [weak self] in
                        self?.onDetectSystemSheet?(true)
                    }
                }
            } else if allowNegativeDetection && lastReportedSystemSheet != false {
                lastReportedSystemSheet = false
                DispatchQueue.main.async { [weak self] in
                    self?.onDetectSystemSheet?(false)
                }
            }

            guard let host = hostingVC,
                  let sheet = host.sheetPresentationController,
                  host.presentingViewController != nil,
                  !host.isBeingDismissed
            else {
                return
            }

            if sheet.prefersGrabberVisible {
                sheet.prefersGrabberVisible = false
            }

            if isPad {
                if sheet.preferredCornerRadius != 20 {
                    sheet.preferredCornerRadius = 20
                }
                // iOS 18 sizes the sheet with `presentationSizing(.fitted)`.
                if #unavailable(iOS 18.0), desiredHeight > 0 {
                    let size = CGSize(width: bayaanTabletSheetWidth, height: desiredHeight.rounded(.up))
                    if sheet.presentedViewController.preferredContentSize != size {
                        sheet.presentedViewController.preferredContentSize = size
                    }
                }
                configuredHost = host
                configuredIsPad = true
                return
            }

            let cornerRadius = BayaanScale.ms(20)
            if sheet.preferredCornerRadius != cornerRadius {
                sheet.preferredCornerRadius = cornerRadius
            }
            if !sheet.prefersEdgeAttachedInCompactHeight {
                sheet.prefersEdgeAttachedInCompactHeight = true
            }
            if sheet.prefersScrollingExpandsWhenScrolledToEdge {
                sheet.prefersScrollingExpandsWhenScrolledToEdge = false
            }
            if sheet.largestUndimmedDetentIdentifier != nil {
                sheet.largestUndimmedDetentIdentifier = nil
            }

            let needsInitialDetentInstall = configuredHost !== host
                || configuredIsPad != false
                || sheet.detents.count != 1
                || sheet.detents.first?.identifier != Self.fitDetentId

            if needsInitialDetentInstall {
                let fitDetent = UISheetPresentationController.Detent.custom(identifier: Self.fitDetentId) { [weak self] context in
                    guard let self else { return context.maximumDetentValue }
                    return self.resolvedCustomDetentHeight(context: context)
                }
                sheet.detents = [fitDetent]
                sheet.selectedDetentIdentifier = Self.fitDetentId
                configuredHost = host
                configuredIsPad = false
                lastAppliedHeight = desiredHeight
                lastAppliedFixedFraction = fixedHeightFraction
                lastAppliedMaxFraction = maxHeightFraction
                return
            }

            let heightChanged = abs(desiredHeight - lastAppliedHeight) > 1.0 && desiredHeight > 0
            let fixedChanged = fixedHeightFraction != lastAppliedFixedFraction
            let maxChanged = maxHeightFraction != lastAppliedMaxFraction
            guard heightChanged || fixedChanged || maxChanged else { return }

            lastAppliedHeight = desiredHeight
            lastAppliedFixedFraction = fixedHeightFraction
            lastAppliedMaxFraction = maxHeightFraction

            if hasCompletedInitialAppear && !fromWillAppear {
                sheet.animateChanges {
                    sheet.invalidateDetents()
                }
            } else {
                sheet.invalidateDetents()
            }
        }
    }
}
#endif

/// Card width of `AdaptiveActionSheet.tsx` `TabletSheet`.
let bayaanTabletSheetWidth: CGFloat = 560

#if os(iOS)
/// Makes an iPad form sheet as tall as its card instead of the system's default height.
/// `BayaanNativeSheetDetentHost` does the same on iOS 17.
struct BayaanFittedSheetSizingModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.presentationSizing(.fitted)
        } else {
            content
        }
    }
}
#endif
