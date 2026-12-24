import Foundation
import Observation
import SwiftUI

/// The root views that are on screen, in the order they opened. iPadOS can show several, and they
/// share the keyboard registry and the widget bridge, so when one closes another must take over.
@MainActor
@Observable
final class RootWindowTracker {
    static let shared = RootWindowTracker()

    private(set) var openWindows: [UUID] = []

    init() {}

    func opened(_ id: UUID) {
        guard !openWindows.contains(id) else { return }
        openWindows.append(id)
    }

    func closed(_ id: UUID) {
        openWindows.removeAll { $0 == id }
    }

    /// True for the newest remaining window when any window has closed.
    nonisolated static func shouldTakeOver(_ id: UUID, from old: [UUID], to new: [UUID]) -> Bool {
        new.last == id && old.contains { !new.contains($0) }
    }
}

/// Observes `RootWindowTracker` in its own small view so that a window opening or closing does not
/// invalidate the body of `BayaanRootView`.
struct RootWindowTakeoverView: View {
    let windowID: UUID
    let onTakeOver: () -> Void

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .onChange(of: RootWindowTracker.shared.openWindows) { old, new in
                if RootWindowTracker.shouldTakeOver(windowID, from: old, to: new) {
                    onTakeOver()
                }
            }
    }
}
