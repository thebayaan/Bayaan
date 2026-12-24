import BayaanCoreModels
import Foundation

extension MushafReaderStore {
    /// Lock-protected cancellation bag automatically cancelling all active background shaping,
    /// hydration, and reading-list tasks when `MushafReaderStore` deinitializes (`[R3-B1]`).
    final class PendingWorkCancellationBag: @unchecked Sendable {
        private let lock = NSLock()
        private var windowHydrationTask: Task<Void, Never>?
        private var windowHydrationCanceller: MushafOperationCanceller?
        private var shapingTask: Task<Void, Never>?
        private var shapingCanceller: MushafOperationCanceller?
        private var readingListTask: Task<Void, Never>?
        private var readingListCanceller: MushafOperationCanceller?
        private var toastDismissTask: Task<Void, Never>?
        private var searchFlashTask: Task<Void, Never>?
        private var zoomBridgeOwnerId: ObjectIdentifier?

        func setZoomBridgeOwnerId(_ id: ObjectIdentifier?) {
            lock.lock()
            zoomBridgeOwnerId = id
            lock.unlock()
        }

        func setWindowHydration(task: Task<Void, Never>?, canceller: MushafOperationCanceller?) {
            lock.lock()
            windowHydrationTask = task
            windowHydrationCanceller = canceller
            lock.unlock()
        }

        func setShaping(task: Task<Void, Never>?, canceller: MushafOperationCanceller?) {
            lock.lock()
            shapingTask = task
            shapingCanceller = canceller
            lock.unlock()
        }

        func setReadingList(task: Task<Void, Never>?, canceller: MushafOperationCanceller?) {
            lock.lock()
            readingListTask = task
            readingListCanceller = canceller
            lock.unlock()
        }

        func setToastDismiss(task: Task<Void, Never>?) {
            lock.lock()
            toastDismissTask = task
            lock.unlock()
        }

        func setSearchFlash(task: Task<Void, Never>?) {
            lock.lock()
            searchFlashTask = task
            lock.unlock()
        }

        func cancelAll() {
            lock.lock()
            let wt = windowHydrationTask
            let wc = windowHydrationCanceller
            let st = shapingTask
            let sc = shapingCanceller
            let rt = readingListTask
            let rc = readingListCanceller
            let tt = toastDismissTask
            let ft = searchFlashTask
            let zId = zoomBridgeOwnerId
            windowHydrationTask = nil
            windowHydrationCanceller = nil
            shapingTask = nil
            shapingCanceller = nil
            readingListTask = nil
            readingListCanceller = nil
            toastDismissTask = nil
            searchFlashTask = nil
            zoomBridgeOwnerId = nil
            lock.unlock()

            wc?.cancel()
            wt?.cancel()
            sc?.cancel()
            st?.cancel()
            rc?.cancel()
            rt?.cancel()
            tt?.cancel()
            ft?.cancel()
            if let zId {
                Task { @MainActor in
                    MushafZoomChromeBridge.shared.unregister(id: zId)
                }
            }
        }

        deinit {
            cancelAll()
        }
    }
}
