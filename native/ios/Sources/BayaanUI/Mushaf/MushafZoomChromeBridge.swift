import Foundation

/// Main-actor bridge allowing zoomed `MushafPageFrameView` / `MushafPageCanvasView` surfaces to
/// keep floating Mushaf chrome cleanly hidden while zoomed (`zoomScale > 1.02`) without tight
/// coupling to external pager wrappers.
@MainActor
internal final class MushafZoomChromeBridge {
    static let shared = MushafZoomChromeBridge()

    private var listeners: [ObjectIdentifier: @MainActor (Bool, UInt16) -> Void] = [:]

    private init() {}

    func register(owner: AnyObject, handler: @escaping @MainActor (Bool, UInt16) -> Void) -> ObjectIdentifier {
        let id = ObjectIdentifier(owner)
        listeners[id] = handler
        return id
    }

    func unregister(id: ObjectIdentifier) {
        listeners.removeValue(forKey: id)
    }

    func notify(isZoomed: Bool, pageNumber: UInt16) {
        for handler in listeners.values {
            handler(isZoomed, pageNumber)
        }
    }
}
