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
    #endif

    public func setMushafPresented(_ presented: Bool) {
        guard isMushafPresented != presented else { return }
        isMushafPresented = presented
        if !presented {
            mushafOrientationLock = .auto
        }
        requestGeometrySync()
    }

    public func setMushafOrientationLock(_ lock: MushafOrientationLock) {
        guard mushafOrientationLock != lock else { return }
        mushafOrientationLock = lock
        if isMushafPresented {
            requestGeometrySync()
        }
    }

    private func requestGeometrySync() {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom != .pad else { return }
        let mask = supportedInterfaceOrientations
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in
                // Geometry updates may be deferred during modal transitions; UIKit still
                // consults `supportedInterfaceOrientationsFor:` on completion.
            }
        }
        #endif
    }
}
