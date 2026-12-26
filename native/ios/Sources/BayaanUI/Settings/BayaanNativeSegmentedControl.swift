import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Native UIKit `UISegmentedControl` Bridge (`M8-04`, `M8-07`)

/// Native iOS `UISegmentedControl` wrapper matching `origin/develop/components/native/NativeSegmentedControl.tsx`:
/// - Automatically renders iOS 26 Liquid Glass capsule inside `ToolbarItem(placement: .principal)` (`M8-04`)
/// - Renders exact `32pt` native `UISegmentedControl` with SF Pro labels inside body scroll views (`M8-07`)
/// - Follows explicit app light/dark mode (`overrideUserInterfaceStyle`) & RTL `semanticContentAttribute`
/// - Preserves container & per-segment XCTest `accessibilityIdentifier`s.
public struct BayaanNativeSegmentedControl: View {
    public let titles: [String]
    public let segmentIdentifiers: [String]
    public let containerIdentifier: String
    @Binding public var selectedIndex: Int
    public let isDarkMode: Bool
    public let isRTL: Bool
    public let preferredWidth: CGFloat?
    public let preferredHeight: CGFloat?
    public let onSelectIndex: ((Int) -> Void)?

    public init(
        titles: [String],
        segmentIdentifiers: [String] = [],
        containerIdentifier: String,
        selectedIndex: Binding<Int>,
        isDarkMode: Bool,
        isRTL: Bool,
        preferredWidth: CGFloat? = nil,
        preferredHeight: CGFloat? = nil,
        onSelectIndex: ((Int) -> Void)? = nil
    ) {
        self.titles = titles
        self.segmentIdentifiers = segmentIdentifiers
        self.containerIdentifier = containerIdentifier
        self._selectedIndex = selectedIndex
        self.isDarkMode = isDarkMode
        self.isRTL = isRTL
        self.preferredWidth = preferredWidth
        self.preferredHeight = preferredHeight
        self.onSelectIndex = onSelectIndex
    }

    public var body: some View {
        #if os(iOS)
        NativeSegmentedControlRepresentable(
            titles: titles,
            segmentIdentifiers: segmentIdentifiers,
            containerIdentifier: containerIdentifier,
            selectedIndex: $selectedIndex,
            isDarkMode: isDarkMode,
            isRTL: isRTL,
            preferredWidth: preferredWidth,
            preferredHeight: preferredHeight,
            onSelectIndex: onSelectIndex
        )
        .frame(width: preferredWidth, height: preferredHeight)
        #else
        Picker("", selection: Binding(
            get: { selectedIndex },
            set: { next in
                selectedIndex = next
                onSelectIndex?(next)
            }
        )) {
            ForEach(Array(titles.enumerated()), id: \.offset) { idx, title in
                Text(title).tag(idx)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: preferredWidth, height: preferredHeight)
        .accessibilityIdentifier(containerIdentifier)
        #endif
    }
}

#if os(iOS)
private final class IdentifiableSegmentedControl: UISegmentedControl, UIGestureRecognizerDelegate {
    var preferredWidth: CGFloat?
    var preferredHeight: CGFloat?
    var segmentTitles: [String] = []
    var segmentIdentifiers: [String] = []
    private var touchDownPoint: CGPoint?
    private var tapFallbackInstalled = false

    override var intrinsicContentSize: CGSize {
        let base = super.intrinsicContentSize
        return CGSize(
            width: preferredWidth ?? base.width,
            height: preferredHeight ?? base.height
        )
    }

    func installTapFallbackIfNeeded() {
        guard !tapFallbackInstalled else { return }
        tapFallbackInstalled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapFallback(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private func segmentIndex(at point: CGPoint) -> Int? {
        guard numberOfSegments > 0, bounds.width > 0, bounds.contains(point) else { return nil }
        let raw = Int(floor((point.x / bounds.width) * CGFloat(numberOfSegments)))
        let clamped = max(0, min(numberOfSegments - 1, raw))
        return effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? (numberOfSegments - 1 - clamped)
            : clamped
    }

    private func commitSegmentIfNeeded(_ targetIndex: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  targetIndex >= 0,
                  targetIndex < self.numberOfSegments,
                  self.selectedSegmentIndex != targetIndex
            else {
                return
            }
            self.selectedSegmentIndex = targetIndex
            self.sendActions(for: .valueChanged)
        }
    }

    @objc private func handleTapFallback(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let point = recognizer.location(in: self)
        guard let targetIndex = segmentIndex(at: point) else { return }
        commitSegmentIfNeeded(targetIndex)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchDownPoint = touches.first?.location(in: self)
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let endPoint = touches.first?.location(in: self)
        let startPoint = touchDownPoint
        touchDownPoint = nil
        super.touchesEnded(touches, with: event)
        guard let endPoint,
              let targetIndex = segmentIndex(at: endPoint)
        else {
            return
        }
        if let startPoint {
            let dx = abs(endPoint.x - startPoint.x)
            let dy = abs(endPoint.y - startPoint.y)
            guard dx < 18, dy < 18 else { return }
        }
        commitSegmentIfNeeded(targetIndex)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchDownPoint = nil
        super.touchesCancelled(touches, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applySegmentAccessibilityIdentifiers()
    }

    func applySegmentAccessibilityIdentifiers() {
        guard !segmentIdentifiers.isEmpty else { return }

        // 1. Recursively locate iOS 17..26 segment subviews (iOS 26 Liquid Glass nests UISegment views
        //    inside an internal content container rather than direct `self.subviews`).
        var matchedByIndex: [Int: UIView] = [:]
        var segmentCandidates: [UIView] = []
        collectSegmentViews(in: self, matchedByIndex: &matchedByIndex, candidates: &segmentCandidates)

        if matchedByIndex.count == segmentTitles.count {
            for (idx, view) in matchedByIndex where idx < segmentIdentifiers.count {
                view.accessibilityIdentifier = segmentIdentifiers[idx]
            }
        } else {
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let ordered = segmentCandidates.sorted { lhs, rhs in
                let lf = lhs.convert(lhs.bounds, to: self)
                let rf = rhs.convert(rhs.bounds, to: self)
                return isRTL ? lf.minX > rf.minX : lf.minX < rf.minX
            }
            for (idx, view) in ordered.prefix(segmentIdentifiers.count).enumerated() {
                view.accessibilityIdentifier = segmentIdentifiers[idx]
            }
        }

        // 2. Also patch any accessibilityElements directly exposed by UIKit on iOS 26.
        if let elements = super.accessibilityElements as? [NSObject], !elements.isEmpty {
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            var matchedElements: [Int: NSObject] = [:]
            for element in elements {
                if let label = element.accessibilityLabel,
                   let idx = segmentTitles.firstIndex(of: label),
                   matchedElements[idx] == nil
                {
                    matchedElements[idx] = element
                }
            }
            if matchedElements.count == segmentTitles.count {
                for (idx, el) in matchedElements where idx < segmentIdentifiers.count {
                    (el as? UIAccessibilityIdentification)?.accessibilityIdentifier = segmentIdentifiers[idx]
                }
            } else {
                let ordered = elements.sorted { lhs, rhs in
                    isRTL
                        ? lhs.accessibilityFrame.minX > rhs.accessibilityFrame.minX
                        : lhs.accessibilityFrame.minX < rhs.accessibilityFrame.minX
                }
                for (idx, el) in ordered.prefix(segmentIdentifiers.count).enumerated() {
                    (el as? UIAccessibilityIdentification)?.accessibilityIdentifier = segmentIdentifiers[idx]
                }
            }
        }
    }

    private func collectSegmentViews(
        in container: UIView,
        matchedByIndex: inout [Int: UIView],
        candidates: inout [UIView]
    ) {
        for subview in container.subviews {
            let typeName = String(describing: type(of: subview))
            let isSegmentView = typeName.contains("UISegment")
            if isSegmentView {
                if let labelText = findFirstLabelText(in: subview),
                   let idx = segmentTitles.firstIndex(of: labelText),
                   matchedByIndex[idx] == nil
                {
                    matchedByIndex[idx] = subview
                } else {
                    candidates.append(subview)
                }
            } else {
                collectSegmentViews(in: subview, matchedByIndex: &matchedByIndex, candidates: &candidates)
            }
        }
    }

    private func findFirstLabelText(in view: UIView) -> String? {
        if let label = view as? UILabel, let text = label.text, !text.isEmpty {
            return text
        }
        for child in view.subviews {
            if let found = findFirstLabelText(in: child) {
                return found
            }
        }
        return nil
    }
}

private struct NativeSegmentedControlRepresentable: UIViewRepresentable {
    let titles: [String]
    let segmentIdentifiers: [String]
    let containerIdentifier: String
    @Binding var selectedIndex: Int
    let isDarkMode: Bool
    let isRTL: Bool
    let preferredWidth: CGFloat?
    let preferredHeight: CGFloat?
    let onSelectIndex: ((Int) -> Void)?

    @MainActor
    final class Coordinator: NSObject {
        var parent: NativeSegmentedControlRepresentable
        var isUpdating = false

        init(_ parent: NativeSegmentedControlRepresentable) {
            self.parent = parent
        }

        @objc func valueChanged(_ sender: UISegmentedControl) {
            guard !isUpdating else { return }
            let idx = sender.selectedSegmentIndex
            guard idx >= 0, idx < parent.titles.count else { return }
            parent.selectedIndex = idx
            parent.onSelectIndex?(idx)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> IdentifiableSegmentedControl {
        let control = IdentifiableSegmentedControl(items: titles)
        control.preferredWidth = preferredWidth
        control.preferredHeight = preferredHeight
        control.segmentTitles = titles
        control.segmentIdentifiers = segmentIdentifiers
        control.accessibilityIdentifier = containerIdentifier
        control.overrideUserInterfaceStyle = isDarkMode ? .dark : .light
        control.semanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        control.selectedSegmentIndex = max(0, min(max(0, titles.count - 1), selectedIndex))
        control.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        control.installTapFallbackIfNeeded()
        return control
    }

    func updateUIView(_ uiView: IdentifiableSegmentedControl, context: Context) {
        context.coordinator.parent = self
        context.coordinator.isUpdating = true
        defer { context.coordinator.isUpdating = false }

        uiView.installTapFallbackIfNeeded()

        if uiView.preferredWidth != preferredWidth || uiView.preferredHeight != preferredHeight {
            uiView.preferredWidth = preferredWidth
            uiView.preferredHeight = preferredHeight
            uiView.invalidateIntrinsicContentSize()
        }

        let targetStyle: UIUserInterfaceStyle = isDarkMode ? .dark : .light
        if uiView.overrideUserInterfaceStyle != targetStyle {
            uiView.overrideUserInterfaceStyle = targetStyle
        }
        let targetSemantics: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        if uiView.semanticContentAttribute != targetSemantics {
            uiView.semanticContentAttribute = targetSemantics
        }
        uiView.accessibilityIdentifier = containerIdentifier
        uiView.segmentTitles = titles
        uiView.segmentIdentifiers = segmentIdentifiers

        if uiView.numberOfSegments != titles.count {
            uiView.removeAllSegments()
            for (idx, title) in titles.enumerated() {
                uiView.insertSegment(withTitle: title, at: idx, animated: false)
            }
        } else {
            for (idx, title) in titles.enumerated() where uiView.titleForSegment(at: idx) != title {
                uiView.setTitle(title, forSegmentAt: idx)
            }
        }

        let clamped = max(0, min(max(0, titles.count - 1), selectedIndex))
        if !uiView.isTracking, uiView.selectedSegmentIndex != clamped {
            uiView.selectedSegmentIndex = clamped
        }
        uiView.applySegmentAccessibilityIdentifiers()
    }
}
#endif
