import BayaanCoreModels
import SwiftUI

private struct PlayerStudyServiceKey: EnvironmentKey {
    static let defaultValue: (any MushafStudyDataSource)? = nil
}

private struct PlayerTranslationFontSizeKey: EnvironmentKey {
    static let defaultValue: CGFloat = 18
}

private struct PlayerVerseTrackingUnavailableKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PlayerUploadsKey: EnvironmentKey {
    static let defaultValue: UserCollectionStore? = nil
}

private struct PlayerStudiedWordKey: EnvironmentKey {
    static let defaultValue: VerseSelectionPayload? = nil
}

/// Moves and releases the player surface; both take the drag's distance, the end also its velocity in pt/s.
@MainActor
struct PlayerPullDownAction {
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
}

private struct PlayerPullDownActionKey: EnvironmentKey {
    static let defaultValue: PlayerPullDownAction? = nil
}

extension EnvironmentValues {
    /// Knows what the user's own recordings are called now; see `UserCollectionStore.shownTrack`.
    var playerUploads: UserCollectionStore? {
        get { self[PlayerUploadsKey.self] }
        set { self[PlayerUploadsKey.self] = newValue }
    }

    /// Set for the lists of the phone player, nil elsewhere.
    var playerPullDownAction: PlayerPullDownAction? {
        get { self[PlayerPullDownActionKey.self] }
        set { self[PlayerPullDownActionKey.self] = newValue }
    }
}

/// Pulled down from its top, a list closes the player instead of bouncing; any other drag scrolls
/// it (`SurfaceScrollable.tsx`).
struct PlayerPullDownToClose: ViewModifier {
    private enum Phase {
        case undecided, following, rejected
    }

    private let isAtTop: Bool
    private let onScroll: (() -> Void)?

    @Environment(\.playerPullDownAction) private var action
    @State private var phase: Phase = .undecided
    @GestureState private var isDragging = false

    init(isAtTop: Bool, onScroll: (() -> Void)? = nil) {
        self.isAtTop = isAtTop
        self.onScroll = onScroll
    }

    func body(content: Content) -> some View {
        content
            .scrollDisabled(phase == .following)
            .simultaneousGesture(drag, including: action == nil && onScroll == nil ? .subviews : .all)
            .onChange(of: isDragging) { _, dragging in
                // A drag the system cancels never reaches `onEnded`.
                if !dragging { end(translationY: 0, velocityY: 0) }
            }
    }

    /// Global coordinates, because the player moves with the finger. The first movement decides.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                var current = phase
                if current == .undecided {
                    let closes = action != nil && isAtTop && TabletPlayerLayout.isDismissDrag(value.translation)
                    current = closes ? .following : .rejected
                    phase = current
                }
                if current == .following {
                    action?.onChanged(value.translation.height)
                } else {
                    onScroll?()
                }
            }
            .onEnded { value in
                end(translationY: value.translation.height, velocityY: value.velocity.height)
            }
    }

    private func end(translationY: CGFloat, velocityY: CGFloat) {
        let wasFollowing = phase == .following
        phase = .undecided
        if wasFollowing { action?.onEnded(translationY, velocityY) }
    }
}

/// Set by `FullPlayerView` for the `PlayerQuranView` of both the phone and the tablet layout.
extension EnvironmentValues {
    var playerStudyService: (any MushafStudyDataSource)? {
        get { self[PlayerStudyServiceKey.self] }
        set { self[PlayerStudyServiceKey.self] = newValue }
    }

    var playerTranslationFontSize: CGFloat {
        get { self[PlayerTranslationFontSizeKey.self] }
        set { self[PlayerTranslationFontSizeKey.self] = newValue }
    }

    /// The verse sheet the player has open, for the box around the word under study.
    var playerStudiedWord: VerseSelectionPayload? {
        get { self[PlayerStudiedWordKey.self] }
        set { self[PlayerStudiedWordKey.self] = newValue }
    }

    var playerVerseTrackingUnavailable: Bool {
        get { self[PlayerVerseTrackingUnavailableKey.self] }
        set { self[PlayerVerseTrackingUnavailableKey.self] = newValue }
    }
}
