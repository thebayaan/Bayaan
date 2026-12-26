import SwiftUI
#if os(iOS)
import UIKit
#endif

extension View {
    /// The surface of the floating tab bar and mini player below iOS 26: `FrostedView.tsx`'s blur with
    /// the border `BottomTabBar.tsx` and `FloatingPlayer` give it. Their shadow is cut off by their
    /// `overflow: 'hidden'`.
    func frostedCapsule(theme: BayaanTheme) -> some View {
        background {
            #if os(iOS)
            FrostedBlur(isDark: theme.isDarkMode)
                .clipShape(Capsule(style: .continuous))
                .allowsHitTesting(false)
                .background {
                    // Takes the touches between and beside the buttons, as `FrostedView` does. Without it
                    // they reach the row behind the bar.
                    Capsule(style: .continuous).fill(Color.black.opacity(0.001))
                }
            #else
            Capsule(style: .continuous).fill(theme.floatingPillColor)
            #endif
        }
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(theme.text.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

#if os(iOS)
/// The effects expo-blur uses for its `light` and `dark` tints.
private struct FrostedBlur: UIViewRepresentable {
    let isDark: Bool

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: nil)
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        view.effect = UIBlurEffect(style: isDark ? .dark : .light)
    }
}
#endif
