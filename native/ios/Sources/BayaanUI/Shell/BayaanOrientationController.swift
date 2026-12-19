import Foundation
#if os(iOS)
import UIKit
#endif

/// Authoritative iPhone/iPad interface orientation policy matching `develop-ref/app/_layout.tsx:277-279`
/// (`usePhoneOrientation('portrait')`) and `mushaf.tsx` (landscape allowed inside Mushaf):
/// - **iPad (`.pad`)**: rotates freely (`.all`) everywhere.
/// - **iPhone outside Mushaf**: strictly locked to `.portrait` across all 5 tabs & modals.
/// - **iPhone inside Mushaf**: follows `MushafOrientationLock` (`.auto` -> `.allButUpsideDown`,
///   `.portrait` -> `.portrait`, `.landscape` -> `.landscape`).
@MainActor
public final class BayaanOrientationPolicy {
    public static let shared = BayaanOrientationPolicy()

    public private(set) var isMushafPresented: Bool = false
    public private(set) var mushafOrientationLock: MushafOrientationLock = .auto
    private var pendingGeometryRetryTask: Task<Void, Never>?

    public init() {}

    #if os(iOS)
    public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return .all
        }
        guard isMushafPresented else {
            return .portrait
        }
        switch mushafOrientationLock {
        case .auto:
            return [.portrait, .landscapeLeft, .landscapeRight]
        case .portrait:
            return .portrait
        case .landscape:
            return .landscape
        }
    }

    /// Pure testable calculation matching `supportedInterfaceOrientations`.
    public static func resolvedMask(
        isPad: Bool,
        isMushafPresented: Bool,
        mushafOrientationLock: MushafOrientationLock
    ) -> UIInterfaceOrientationMask {
        if isPad {
            return .all
        }
        guard isMushafPresented else {
            return .portrait
        }
        switch mushafOrientationLock {
        case .auto:
            return [.portrait, .landscapeLeft, .landscapeRight]
        case .portrait:
            return .portrait
        case .landscape:
            return .landscape
        }
    }

    /// Returns `true` when `orientation` is permitted by `mask`.
    public static func mask(
        _ mask: UIInterfaceOrientationMask,
        contains orientation: UIInterfaceOrientation
    ) -> Bool {
        switch orientation {
        case .portrait:
            return mask.contains(.portrait)
        case .portraitUpsideDown:
            return mask.contains(.portraitUpsideDown)
        case .landscapeLeft:
            return mask.contains(.landscapeLeft)
        case .landscapeRight:
            return mask.contains(.landscapeRight)
        case .unknown:
            return true
        @unknown default:
            return true
        }
    }
    #endif

    public func setMushafPresented(_ presented: Bool) {
        guard isMushafPresented != presented else { return }
        isMushafPresented = presented
        if !presented {
            mushafOrientationLock = .auto
        }
        pendingGeometryRetryTask?.cancel()
        pendingGeometryRetryTask = nil
        requestGeometrySync(attempt: 0)
    }

    public func setMushafOrientationLock(_ lock: MushafOrientationLock) {
        guard mushafOrientationLock != lock else { return }
        mushafOrientationLock = lock
        if isMushafPresented {
            pendingGeometryRetryTask?.cancel()
            pendingGeometryRetryTask = nil
            requestGeometrySync(attempt: 0)
        }
    }

    /// Re-synchronizes UIKit window geometry immediately after modal dismissal completes
    /// (e.g. `.fullScreenCover(onDismiss:)`) so dismissing Mushaf from landscape reliably
    /// returns iPhone to portrait once the UIKit transition transaction settles.
    public func resyncOrientationAfterDismiss() {
        pendingGeometryRetryTask?.cancel()
        pendingGeometryRetryTask = nil
        requestGeometrySync(attempt: 0)
    }

    private func requestGeometrySync(attempt: Int) {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom != .pad else { return }
        let mask = supportedInterfaceOrientations
        let maxAttempts = 3
        var needsPostTransitionRetry = false

        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var vc = window.rootViewController
                while let current = vc {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    vc = current.presentedViewController
                }
            }

            let currentOrientation = windowScene.effectiveGeometry.interfaceOrientation
            if !Self.mask(mask, contains: currentOrientation) {
                needsPostTransitionRetry = true
            }

            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { [weak self] _ in
                guard attempt < maxAttempts else { return }
                Task { @MainActor [weak self] in
                    self?.scheduleGeometryRetry(nextAttempt: attempt + 1)
                }
            }
        }

        if needsPostTransitionRetry && attempt < maxAttempts {
            scheduleGeometryRetry(nextAttempt: attempt + 1)
        }
        #else
        _ = attempt
        #endif
    }

    #if os(iOS)
    private func scheduleGeometryRetry(nextAttempt: Int) {
        pendingGeometryRetryTask?.cancel()
        let delayMs: Int64 = nextAttempt == 1 ? 80 : 200
        pendingGeometryRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            self.pendingGeometryRetryTask = nil

            let expectedMask = self.supportedInterfaceOrientations
            let stillMismatched = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .contains { !Self.mask(expectedMask, contains: $0.effectiveGeometry.interfaceOrientation) }

            if stillMismatched {
                self.requestGeometrySync(attempt: nextAttempt)
            }
        }
    }
    #endif
}
