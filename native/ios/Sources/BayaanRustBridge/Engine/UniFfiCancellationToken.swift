import BayaanCoreModels
import BayaanFFI
import Foundation

/// Live Swift 6 wrapper around Rust's `BayaanFFI.FfiCancellationToken`.
public final class UniFfiCancellationToken: BayaanCoreModels.EngineCancellationToken, @unchecked Sendable {
    public let rawToken: BayaanFFI.FfiCancellationToken

    public init(rawToken: BayaanFFI.FfiCancellationToken = BayaanFFI.FfiCancellationToken()) {
        self.rawToken = rawToken
    }

    public func cancel() {
        rawToken.cancel()
    }

    public var isCancelled: Bool {
        rawToken.isCancelled()
    }
}

func unwrapFfiCancelToken(_ token: (any BayaanCoreModels.EngineCancellationToken)?) -> BayaanFFI.FfiCancellationToken? {
    guard let token else { return nil }
    if let live = token as? UniFfiCancellationToken {
        return live.rawToken
    }
    if token.isCancelled {
        let cancelled = BayaanFFI.FfiCancellationToken()
        cancelled.cancel()
        return cancelled
    }
    return nil
}
