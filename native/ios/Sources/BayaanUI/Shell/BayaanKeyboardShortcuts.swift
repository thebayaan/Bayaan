import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - All 15 Canonical Bound Keys & 3 Menus (`shell_integrations_contract_reference.json`)

/// Exact 15 iPad hardware keyboard shortcuts in menu display order (`services/keyboard/keyCommands.ts:26-46`).
public enum BayaanKeyId: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case space = "space"
    case shiftSpace = "shift-space"
    case optionSpace = "option-space"
    case left = "left"
    case right = "right"
    case cmdLeft = "cmd-left"
    case cmdRight = "cmd-right"
    case cmdL = "cmd-l"
    case cmd1 = "cmd-1"
    case cmd2 = "cmd-2"
    case cmd3 = "cmd-3"
    case cmd4 = "cmd-4"
    case cmd5 = "cmd-5"
    case cmdF = "cmd-f"
    case escape = "escape"

    public var id: String { rawValue }

    /// Raw input token matching `KeyCommandCenter.swift:156-166`.
    public var inputName: String {
        switch self {
        case .space, .shiftSpace, .optionSpace: return "space"
        case .left, .cmdLeft: return "left"
        case .right, .cmdRight: return "right"
        case .cmdL: return "l"
        case .cmd1: return "1"
        case .cmd2: return "2"
        case .cmd3: return "3"
        case .cmd4: return "4"
        case .cmd5: return "5"
        case .cmdF: return "f"
        case .escape: return "escape"
        }
    }

    /// Modifier flags matching `services/keyboard/keyCommands.ts:26-42`.
    public var modifierNames: [String] {
        switch self {
        case .space, .left, .right, .escape:
            return []
        case .shiftSpace:
            return ["shift"]
        case .optionSpace:
            return ["alternate"]
        case .cmdLeft, .cmdRight, .cmdL, .cmd1, .cmd2, .cmd3, .cmd4, .cmd5, .cmdF:
            return ["command"]
        }
    }

    /// Keys without ⌘ or ⌃ (except Escape) can type or move the cursor inside a text field,
    /// so they request `wantsPriorityOverSystemBehavior = true` and step aside while `UITextInput`
    /// is first responder (`KeyCommandCenter.swift:43-45`).
    public var typesText: Bool {
        self != .escape && !modifierNames.contains("command") && !modifierNames.contains("control")
    }
}

/// Exact 3 iPadOS menu-bar / ⌘-hold HUD groups in display order (`keyCommands.ts:49`).
public enum BayaanKeyMenuId: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case playback
    case go
    case reader

    public var id: String { rawValue }

    public var menuIdentifier: String {
        "com.bayaan.keyboard.\(rawValue)"
    }

    public func localizedTitle(engine: (any BayaanEngineProtocol)?) -> String {
        let isArabic = engine?.currentLanguage() == .ar
        let key: String
        let fallback: String
        switch self {
        case .playback:
            key = "common:keyboard.menus.playback"
            fallback = isArabic ? "التشغيل" : "Playback"
        case .go:
            key = "common:keyboard.menus.go"
            fallback = isArabic ? "انتقال" : "Go"
        case .reader:
            key = "common:keyboard.menus.reader"
            fallback = isArabic ? "القارئ" : "Reader"
        }
        guard let engine else { return fallback }
        let translated = engine.translate(key)
        if translated.isEmpty || translated == key || translated.contains("keyboard.menus.") {
            return fallback
        }
        return translated
    }
}

/// Exact 6 keyboard shortcut priority layers (`shell_integrations_contract_reference.json:1114-1179`).
public enum BayaanKeyboardLayerKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    /// Layer 1 (`base: true`): `space`, `cmd-left`, `cmd-right`, `escape`.
    case appBase = "AppKeyCommands"
    /// Layer 2: `cmd-1`..`cmd-5`, `cmd-f` when tabs are visible and FullPlayer is closed.
    case tabletSidebar = "TabletSidebar"
    /// Layer 3: `space`, `shift-space`, `option-space`, `left`, `right`, `cmd-f`, `escape` in Mushaf.
    case reader = "ReaderKeyCommands"
    /// Layer 4: `left` (-15s, repeatable), `right` (+15s, repeatable), `cmd-l` (Follow Along) in FullPlayer.
    case player = "PlayerKeyCommands"
    /// Layer 5: Suppression layer (`covers: space, shift-space, left, right` or `space, shift-space` in Word Study).
    case verseActionsSuppression = "VerseActionsSheet"
    /// Layer 6: `left` (next word RTL), `right` (previous word RTL) while Word Study is active.
    case wordStudy = "WordStudyContent"

    public var id: String { rawValue }

    /// Canonical precedence rank: base sits at 0; higher screen layers override lower layers.
    public var priorityRank: Int {
        switch self {
        case .appBase: return 0
        case .tabletSidebar: return 1
        case .reader: return 2
        case .player: return 3
        case .verseActionsSuppression: return 4
        case .wordStudy: return 5
        }
    }

    public var isBase: Bool {
        self == .appBase
    }
}

/// Single bound keyboard shortcut entry.
public struct BayaanKeyBinding: Sendable {
    public let key: BayaanKeyId
    public let title: String
    public let menu: BayaanKeyMenuId
    public let enabled: Bool
    public let repeatable: Bool
    public let action: @MainActor () -> Void

    public init(
        key: BayaanKeyId,
        title: String,
        menu: BayaanKeyMenuId,
        enabled: Bool = true,
        repeatable: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.key = key
        self.title = title
        self.menu = menu
        self.enabled = enabled
        self.repeatable = repeatable
        self.action = action
    }
}

/// Immutable snapshot of a resolved shortcut exposed to UIKit `UIMenuBuilder` and tests.
public struct BayaanResolvedKeyCommand: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { key.rawValue }
    public let key: BayaanKeyId
    public let title: String
    public let menu: BayaanKeyMenuId
    public let enabled: Bool
    public let repeatable: Bool

    public var menuShapeSignature: String {
        "\(key.rawValue)|\(title)|\(menu.rawValue)|\(repeatable)"
    }

    public init(
        key: BayaanKeyId,
        title: String,
        menu: BayaanKeyMenuId,
        enabled: Bool,
        repeatable: Bool
    ) {
        self.key = key
        self.title = title
        self.menu = menu
        self.enabled = enabled
        self.repeatable = repeatable
    }
}

/// Registered keyboard layer entry inside `BayaanKeyCommandRegistry`.
public struct BayaanKeyLayerEntry: Sendable {
    public let kind: BayaanKeyboardLayerKind
    public let isBase: Bool
    public var bindings: [BayaanKeyBinding]
    public var covers: Set<BayaanKeyId>
    public let insertionOrder: UInt64
    public let owner: UUID?

    public init(
        kind: BayaanKeyboardLayerKind,
        isBase: Bool? = nil,
        bindings: [BayaanKeyBinding],
        covers: Set<BayaanKeyId> = [],
        insertionOrder: UInt64 = 0,
        owner: UUID? = nil
    ) {
        self.kind = kind
        self.isBase = isBase ?? kind.isBase
        self.bindings = bindings
        self.covers = covers
        self.insertionOrder = insertionOrder
        self.owner = owner
    }
}

// MARK: - 6-Layer Precedence Resolver & MainActor Registry (`services/keyboard/keyCommands.ts` 1:1)

/// Central MainActor keyboard shortcut registry implementing the exact 6-layer precedence rules
/// from `develop-ref/services/keyboard/keyCommands.ts`:
/// - Base layers (`isBase == true`) always sit beneath screen layers.
/// - Higher screen layers override keys bound by lower layers.
/// - `covers` suppresses screen-layer bindings beneath without suppressing `base` app-wide bindings.
@MainActor
@Observable
public final class BayaanKeyCommandRegistry {
    public static let shared = BayaanKeyCommandRegistry()

    public private(set) var effectiveCommands: [BayaanResolvedKeyCommand] = []
    public private(set) var activeLayers: [BayaanKeyboardLayerKind] = []

    @ObservationIgnored private var layersByKind: [BayaanKeyboardLayerKind: BayaanKeyLayerEntry] = [:]
    @ObservationIgnored private var effectiveBindingsMap: [BayaanKeyId: BayaanKeyBinding] = [:]
    @ObservationIgnored private var nextInsertionOrder: UInt64 = 1
    @ObservationIgnored private weak var engineRef: (any BayaanEngineProtocol)?

    /// Test override enabling keyboard registration on macOS or iPhone test hosts.
    @ObservationIgnored public var isSupportedOverride: Bool?

    public var isSupported: Bool {
        if let override = isSupportedOverride { return override }
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }

    public init() {}

    public func bindEngine(_ engine: any BayaanEngineProtocol) {
        self.engineRef = engine
        syncMenuSystem()
    }

    /// Installs or replaces a layer in the 6-layer stack. A view that can be replaced in place passes
    /// its own `owner`, and the same one to `removeLayer(_:owner:)`.
    public func setLayer(
        _ kind: BayaanKeyboardLayerKind,
        bindings: [BayaanKeyBinding],
        covers: Set<BayaanKeyId> = [],
        owner: UUID? = nil
    ) {
        guard isSupported else { return }
        let order = layersByKind[kind]?.insertionOrder ?? {
            let v = nextInsertionOrder
            nextInsertionOrder &+= 1
            return v
        }()
        layersByKind[kind] = BayaanKeyLayerEntry(
            kind: kind,
            isBase: kind.isBase,
            bindings: bindings,
            covers: covers,
            insertionOrder: order,
            owner: owner
        )
        recomputeAndSync()
    }

    /// Removes a layer from the 6-layer stack. With an `owner`, only that owner's layer: SwiftUI can
    /// call an outgoing view's `onDisappear` after its replacement has installed its own layer.
    public func removeLayer(_ kind: BayaanKeyboardLayerKind, owner: UUID? = nil) {
        if let owner, layersByKind[kind]?.owner != owner { return }
        guard layersByKind.removeValue(forKey: kind) != nil else { return }
        recomputeAndSync()
    }

    /// Removes all layers (useful in tests and teardown).
    public func resetAllLayers() {
        layersByKind.removeAll()
        recomputeAndSync()
    }

    /// Installs the VerseActionsSheet suppression layer (`covers`: default 4 keys, or 2 keys in Word Study).
    public func setVerseActionsSuppression(active: Bool, wordStudyShown: Bool = false) {
        if active {
            let covered: Set<BayaanKeyId> = wordStudyShown
                ? [.space, .shiftSpace]
                : [.space, .shiftSpace, .left, .right]
            setLayer(.verseActionsSuppression, bindings: [], covers: covered)
        } else {
            removeLayer(.verseActionsSuppression)
        }
    }

    /// Installs or removes the WordStudyContent RTL word-stepping layer (`left` = next, `right` = previous).
    public func setWordStudyLayer(
        active: Bool,
        canNext: Bool,
        canPrevious: Bool,
        onStep: @escaping @MainActor (Int) -> Void
    ) {
        if active {
            let nextTitle = localizedKeyTitle(
                "sheets:wordView.nextWord",
                fallback: "Next word",
                arFallback: "الكلمة التالية"
            )
            let prevTitle = localizedKeyTitle(
                "sheets:wordView.previousWord",
                fallback: "Previous word",
                arFallback: "الكلمة السابقة"
            )
            setLayer(
                .wordStudy,
                bindings: [
                    BayaanKeyBinding(key: .left, title: nextTitle, menu: .reader, enabled: canNext) {
                        onStep(1)
                    },
                    BayaanKeyBinding(key: .right, title: prevTitle, menu: .reader, enabled: canPrevious) {
                        onStep(-1)
                    },
                ]
            )
        } else {
            removeLayer(.wordStudy)
        }
    }

    /// Pure precedence resolution matching `services/keyboard/keyCommands.ts:117-132`.
    public static func resolveEffectiveBindings(
        from entries: [BayaanKeyLayerEntry]
    ) -> [BayaanKeyId: BayaanKeyBinding] {
        let sorted = entries.sorted { lhs, rhs in
            if lhs.isBase != rhs.isBase { return lhs.isBase }
            if lhs.kind.priorityRank != rhs.kind.priorityRank {
                return lhs.kind.priorityRank < rhs.kind.priorityRank
            }
            return lhs.insertionOrder < rhs.insertionOrder
        }

        let baseKeys: Set<BayaanKeyId> = Set(
            sorted.filter(\.isBase).flatMap { $0.bindings.map(\.key) }
        )
        var resolved: [BayaanKeyId: (binding: BayaanKeyBinding, fromBase: Bool)] = [:]

        for layer in sorted {
            for coveredKey in layer.covers {
                if let current = resolved[coveredKey], !current.fromBase {
                    resolved.removeValue(forKey: coveredKey)
                    // Restore base app-wide binding if a screen layer had previously overridden it
                    // (e.g. VerseActionsSheet over FullPlayer keeps AppKeyCommands Space play/pause!).
                    if baseKeys.contains(coveredKey),
                       let baseBinding = sorted
                        .filter(\.isBase)
                        .flatMap(\.bindings)
                        .last(where: { $0.key == coveredKey })
                    {
                        resolved[coveredKey] = (baseBinding, true)
                    }
                }
            }
            for binding in layer.bindings {
                resolved[binding.key] = (binding, layer.isBase)
            }
        }

        return resolved.mapValues(\.binding)
    }

    /// Returns the currently active binding for a key, if any.
    public func binding(for key: BayaanKeyId) -> BayaanKeyBinding? {
        effectiveBindingsMap[key]
    }

    /// Dispatches a key press to the topmost enabled binding (returns `true` if handled).
    @discardableResult
    public func handleKeyPress(_ key: BayaanKeyId) -> Bool {
        guard let binding = effectiveBindingsMap[key], binding.enabled else {
            return false
        }
        binding.action()
        return true
    }

    public func localizedKeyTitle(
        _ key: String,
        fallback: String,
        arFallback: String? = nil
    ) -> String {
        let isArabic = engineRef?.currentLanguage() == .ar
        let resolvedFallback = (isArabic ? arFallback : nil) ?? fallback
        guard let engine = engineRef else { return resolvedFallback }
        let value = engine.translate(key)
        if value.isEmpty || value == key || value.contains("keyboard.") || value.contains("wordView.") {
            return resolvedFallback
        }
        return value
    }

    private func recomputeAndSync() {
        let allEntries = Array(layersByKind.values)
        activeLayers = allEntries
            .sorted { $0.kind.priorityRank < $1.kind.priorityRank }
            .map(\.kind)

        let map = Self.resolveEffectiveBindings(from: allEntries)
        effectiveBindingsMap = map

        effectiveCommands = BayaanKeyId.allCases.compactMap { keyId in
            guard let binding = map[keyId] else { return nil }
            return BayaanResolvedKeyCommand(
                key: binding.key,
                title: binding.title,
                menu: binding.menu,
                enabled: binding.enabled,
                repeatable: binding.repeatable
            )
        }
        syncMenuSystem()
    }

    private func syncMenuSystem() {
        #if os(iOS)
        let activeMenus = BayaanKeyMenuId.allCases
            .filter { menu in effectiveCommands.contains(where: { $0.menu == menu }) }
            .map { menu in
                BayaanKeyMenuSpec(id: menu, title: menu.localizedTitle(engine: engineRef))
            }
        BayaanKeyCommandCenter.shared.update(
            menus: activeMenus,
            commands: effectiveCommands,
            isSupported: isSupported
        )
        #endif
    }
}

public struct BayaanKeyMenuSpec: Equatable, Sendable {
    public let id: BayaanKeyMenuId
    public let title: String

    public init(id: BayaanKeyMenuId, title: String) {
        self.id = id
        self.title = title
    }
}

// MARK: - Search Focus Coordinator (`services/keyboard/searchFocus.ts`)

public enum BayaanSearchFocusCoordinator {
    public static let requestSearchFocusNotification = Notification.Name("BayaanRequestSearchFocus")

    @MainActor
    private static var pendingFocusRequest: Bool = false

    @MainActor
    public static var hasPendingSearchFocusRequest: Bool {
        pendingFocusRequest
    }

    /// Consumes a queued Cmd+F / `/` search-focus request once `SearchView` is mounted.
    @MainActor
    @discardableResult
    public static func consumePendingSearchFocus() -> Bool {
        guard pendingFocusRequest else { return false }
        pendingFocusRequest = false
        return true
    }

    @MainActor
    public static func requestSearchFocus() {
        pendingFocusRequest = true
        NotificationCenter.default.post(name: requestSearchFocusNotification, object: nil)
        #if os(iOS)
        // Do NOT synchronously focus the current tab's search bar before switching to `.search`
        // (e.g. Surahs' `.searchable` could intercept focus). Instead let `SearchView` consume
        // `requestSearchFocusNotification` / `.onAppear`, and run a short post-transition UIKit
        // fallback once Search's `UISearchController` is visible (`[M9-M1]`).
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            if pendingFocusRequest {
                pendingFocusRequest = false
                focusVisibleSearchBarInKeyWindow()
            }
        }
        #endif
    }

    #if os(iOS)
    /// Explicitly focuses the visible `UISearchController` / `UISearchBar` after `SearchView`
    /// activates `.searchable(isPresented:)` (handles repeated Cmd+F when already presented).
    @MainActor
    @discardableResult
    public static func focusVisibleSearchBarInKeyWindow() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard let window = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first else {
            return false
        }
        if let rootVC = window.rootViewController,
           let searchController = findSearchController(in: rootVC)
        {
            searchController.isActive = true
            searchController.searchBar.becomeFirstResponder()
            return true
        }
        if let searchBar = findSearchBar(in: window) {
            searchBar.becomeFirstResponder()
            return true
        }
        return false
    }

    @MainActor
    private static func findSearchController(in vc: UIViewController) -> UISearchController? {
        if let sc = vc.navigationItem.searchController {
            return sc
        }
        if let presented = vc.presentedViewController,
           let found = findSearchController(in: presented)
        {
            return found
        }
        if let tab = vc as? UITabBarController,
           let selected = tab.selectedViewController,
           let found = findSearchController(in: selected)
        {
            return found
        }
        if let nav = vc as? UINavigationController,
           let top = nav.topViewController,
           let found = findSearchController(in: top)
        {
            return found
        }
        for child in vc.children where !isHiddenOnScreen(child) {
            if let found = findSearchController(in: child) {
                return found
            }
        }
        return nil
    }

    /// The shells keep the other tabs mounted at zero opacity, each with its own search controller.
    @MainActor
    private static func isHiddenOnScreen(_ vc: UIViewController) -> Bool {
        var view = vc.viewIfLoaded
        while let current = view {
            if current.isHidden || current.alpha <= 0.01 {
                return true
            }
            view = current.superview
        }
        return false
    }

    @MainActor
    private static func findSearchBar(in view: UIView) -> UISearchBar? {
        guard !view.isHidden, view.alpha > 0.01 else { return nil }
        if let bar = view as? UISearchBar, bar.window != nil {
            return bar
        }
        for subview in view.subviews {
            if let found = findSearchBar(in: subview) {
                return found
            }
        }
        return nil
    }
    #endif
}

// MARK: - iPad UIKit Menu Bar & ⌘-Hold HUD Integration (`KeyCommandCenter.swift` 1:1)

#if os(iOS)
/// Native UIKit responder/menu bridge matching `develop-ref/modules/bayaan-keyboard/ios/KeyCommandCenter.swift`.
/// Forwarded from `BayaanAppDelegate`:
/// - `override func buildMenu(with builder: UIMenuBuilder)`
/// - `override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool`
/// - `@objc func bayaanKeyCommand(_ sender: UIKeyCommand)`
@MainActor
public final class BayaanKeyCommandCenter {
    public static let shared = BayaanKeyCommandCenter()

    /// Action selector dispatched up the responder chain (`KeyCommandCenter.swift:17`).
    public static let action = NSSelectorFromString("bayaanKeyCommand:")

    private var menus: [BayaanKeyMenuSpec] = []
    private var commands: [BayaanResolvedKeyCommand] = []

    private init() {}

    public func update(
        menus: [BayaanKeyMenuSpec],
        commands: [BayaanResolvedKeyCommand],
        isSupported: Bool
    ) {
        let needsRebuild = menus != self.menus
            || commands.map(\.menuShapeSignature) != self.commands.map(\.menuShapeSignature)
        self.menus = menus
        self.commands = commands
        if needsRebuild && isSupported {
            UIMenuSystem.main.setNeedsRebuild()
        }
    }

    public func buildMenu(with builder: UIMenuBuilder) {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              builder.system == .main,
              !commands.isEmpty
        else {
            return
        }

        // Remove system .find menu whenever Cmd+F is bound (`KeyCommandCenter.swift:108-111`).
        if builder.menu(for: .find) != nil,
           commands.contains(where: { $0.key == .cmdF })
        {
            builder.remove(menu: .find)
        }

        for menu in menus {
            let children = commands
                .filter { $0.menu == menu.id }
                .map(makeUIKeyCommand)
            guard !children.isEmpty else { continue }
            let element = UIMenu(
                title: menu.title,
                identifier: UIMenu.Identifier(menu.id.menuIdentifier),
                children: children
            )
            if builder.menu(for: .window) != nil {
                builder.insertSibling(element, beforeMenu: .window)
            } else {
                builder.insertChild(element, atEndOfMenu: .root)
            }
        }
    }

    public func canPerform(_ sender: Any?) -> Bool {
        guard let command = resolvedCommand(for: sender), command.enabled else {
            return false
        }
        return !(command.key.typesText && Self.isEditingText())
    }

    public func perform(_ sender: Any?) {
        guard canPerform(sender), let command = resolvedCommand(for: sender) else {
            return
        }
        BayaanKeyCommandRegistry.shared.handleKeyPress(command.key)
    }

    private func resolvedCommand(for sender: Any?) -> BayaanResolvedKeyCommand? {
        guard let rawId = (sender as? UIKeyCommand)?.propertyList as? String,
              let key = BayaanKeyId(rawValue: rawId)
        else {
            return nil
        }
        return commands.first(where: { $0.key == key })
    }

    private func makeUIKeyCommand(_ command: BayaanResolvedKeyCommand) -> UIKeyCommand {
        let key = UIKeyCommand(
            title: command.title,
            action: Self.action,
            input: Self.uiKitInput(for: command.key),
            modifierFlags: Self.uiKitModifiers(for: command.key),
            propertyList: command.key.rawValue
        )
        key.wantsPriorityOverSystemBehavior = command.key.typesText
        if #available(iOS 17.0, *) {
            key.allowsAutomaticLocalization = false
        }
        return key
    }

    private static func uiKitInput(for key: BayaanKeyId) -> String {
        switch key.inputName {
        case "space": return " "
        case "left": return UIKeyCommand.inputLeftArrow
        case "right": return UIKeyCommand.inputRightArrow
        case "up": return UIKeyCommand.inputUpArrow
        case "down": return UIKeyCommand.inputDownArrow
        case "escape": return UIKeyCommand.inputEscape
        default: return key.inputName
        }
    }

    private static func uiKitModifiers(for key: BayaanKeyId) -> UIKeyModifierFlags {
        var flags: UIKeyModifierFlags = []
        for mod in key.modifierNames {
            switch mod {
            case "command": flags.insert(.command)
            case "shift": flags.insert(.shift)
            case "alternate": flags.insert(.alternate)
            case "control": flags.insert(.control)
            default: break
            }
        }
        return flags
    }

    /// True while a text field or text view is first responder (`KeyCommandCenter.swift:183-185`).
    private static func isEditingText() -> Bool {
        BayaanFirstResponderProbe.current() is UITextInput
    }
}

@MainActor
private enum BayaanFirstResponderProbe {
    static weak var found: UIResponder?

    static func current() -> UIResponder? {
        found = nil
        UIApplication.shared.sendAction(
            #selector(UIResponder.bayaanKeyboardFirstResponderProbe(_:)),
            to: nil,
            from: nil,
            for: nil
        )
        return found
    }
}

private extension UIResponder {
    @objc func bayaanKeyboardFirstResponderProbe(_ sender: Any?) {
        BayaanFirstResponderProbe.found = self
    }
}
#endif

// MARK: - iPad Pointer Hover States (`hooks/useHover.ts` + `TabletSidebar.tsx:128-154`)

/// Exact `develop-ref` iPad pointer hover tokens:
/// - Selected background: `text.opacity(0.08)`
/// - Pressed background: `text.opacity(0.06)`
/// - Hovered background: `text.opacity(0.04)` (trackpad/mouse pointer only)
public enum BayaanPointerHoverTokens {
    public static let hoverBackgroundAlpha: Double = 0.04
    public static let pressedBackgroundAlpha: Double = 0.06
    public static let selectedBackgroundAlpha: Double = 0.08
    public static let defaultCornerRadius: CGFloat = 12
}

/// Interactive button style matching `TabletSidebar.tsx` hover/press/selected states.
public struct BayaanPointerHoverButtonStyle: ButtonStyle {
    @Environment(\.bayaanTheme) private var theme
    @State private var isHovered: Bool = false

    public let isSelected: Bool
    public let cornerRadius: CGFloat
    public let pressScale: CGFloat

    public init(
        isSelected: Bool = false,
        cornerRadius: CGFloat = BayaanPointerHoverTokens.defaultCornerRadius,
        pressScale: CGFloat = 0.98
    ) {
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
        self.pressScale = pressScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        let backgroundAlpha: Double = {
            if isSelected {
                return BayaanPointerHoverTokens.selectedBackgroundAlpha
            }
            if configuration.isPressed {
                return BayaanPointerHoverTokens.pressedBackgroundAlpha
            }
            if isHovered {
                return BayaanPointerHoverTokens.hoverBackgroundAlpha
            }
            return 0
        }()

        return configuration.label
            .background(
                theme.text.opacity(backgroundAlpha),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(configuration.isPressed ? pressScale : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

/// Non-button pointer hover surface modifier matching `useHover.ts`.
public struct BayaanPointerHoverModifier: ViewModifier {
    @Environment(\.bayaanTheme) private var theme
    @State private var isHovered: Bool = false

    public let isSelected: Bool
    public let cornerRadius: CGFloat

    public init(
        isSelected: Bool = false,
        cornerRadius: CGFloat = BayaanPointerHoverTokens.defaultCornerRadius
    ) {
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        let alpha: Double = isSelected
            ? BayaanPointerHoverTokens.selectedBackgroundAlpha
            : (isHovered ? BayaanPointerHoverTokens.hoverBackgroundAlpha : 0)
        return content
            .background(
                theme.text.opacity(alpha),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

public extension View {
    /// Applies exact iPad pointer hover highlight (`0.04` hover / `0.08` selected).
    func bayaanPointerHover(
        isSelected: Bool = false,
        cornerRadius: CGFloat = BayaanPointerHoverTokens.defaultCornerRadius
    ) -> some View {
        modifier(BayaanPointerHoverModifier(isSelected: isSelected, cornerRadius: cornerRadius))
    }
}
