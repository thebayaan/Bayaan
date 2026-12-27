import SwiftUI

/// Temporary switches to find what loops on iOS 17. Not for the app.
enum BayaanExperiment {
    static func has(_ name: String) -> Bool {
        (UserDefaults.standard.string(forKey: "BayaanExp") ?? "")
            .split(separator: "+").contains(Substring(name))
    }
}

extension View {
    @ViewBuilder
    func unlessExperiment<Changed: View>(_ name: String, @ViewBuilder _ transform: (Self) -> Changed) -> some View {
        if BayaanExperiment.has(name) {
            self
        } else {
            transform(self)
        }
    }
}

extension View {
    func bayaanNestedSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        background {
            Color.clear.sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
        }
    }
}
