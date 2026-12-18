import BayaanUI
import Foundation

/// Live on-device ONNX Runtime inference backend for Tilawa v2.1 (`c16-l128`)
/// and 2-pass `secondLook` (`quran-asr-small.int8.onnx`) on iOS (`ADR-005`, `FFI_SPEC.md` §1.2).
///
/// Backed strictly by dual-mutex `BayaanOrtSessionManager`:
/// - Independent `_tilawaMutex` and `_judgeMutex` (36 MB judge NEVER blocks real-time Tilawa streaming).
/// - Zero `NSData -> [Float]` copies: packed Little-Endian `Data` crosses directly between Rust UniFFI and ORT.
/// - Tilawa `c16-l128`: pinned strictly to CPU EP (`useCoreML: false`, 2 intra-op / 1 inter-op thread,
///   `ORT_ENABLE_ALL`) matching `develop-ref/services/recitation/v1/engine.ts:94` and avoiding the
///   565-subgraph CoreML EP fragmentation hang on dynamic-int8 Zipformer (~200ms load, ~6.5ms/window).
/// - Judge `quran-asr-small.int8.onnx`: pinned strictly to CPU EP, 1 intra/inter thread, no CPU arena/mem pattern.
/// - 5-minute idle unload timer + automatic `UIApplication.didReceiveMemoryWarningNotification` eviction.
/// - Strictly ONNX Runtime backed (zero legacy fallback paths).
public final class OnnxIosInferenceBackend: RecitationInferenceBackend, @unchecked Sendable {
    private let ortManager = BayaanOrtSessionManager()
    private let errorLock = NSLock()
    private var _lastError: String?

    public init(idleUnloadSeconds: TimeInterval = 300.0) {
        ortManager.idleUnloadSeconds = idleUnloadSeconds
    }

    public var isAvailable: Bool {
        BayaanOrtSessionManager.isAvailable
    }

    public var isTilawaLoaded: Bool {
        ortManager.isTilawaLoaded
    }

    public var isJudgeLoaded: Bool {
        ortManager.isJudgeLoaded
    }

    public var lastError: String? {
        errorLock.withLock { _lastError }
    }

    private func setLastError(_ message: String?) {
        errorLock.withLock { _lastError = message }
    }

    public func loadTilawa(modelURL: URL, config: OnnxInferenceConfig = OnnxInferenceConfig()) -> Bool {
        guard BayaanOrtSessionManager.isAvailable else {
            setLastError("ONNX Runtime C API is unavailable.")
            return false
        }
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            setLastError("Tilawa model file is missing (\(modelURL.lastPathComponent)).")
            return false
        }
        // CPU EP (`useCoreML: false`) avoids 565-partition CoreML EP graph fragmentation on
        // dynamic-int8 Zipformer (`tilawa-v2-full-c16-l128-int8-1.onnx`), matching `develop-ref`.
        let loaded = ortManager.loadTilawa(
            atPath: modelURL.path,
            intraOpThreads: Int32(min(2, max(1, config.intraOpThreads))),
            useCoreML: false
        )
        if loaded {
            setLastError(nil)
        } else {
            setLastError("Failed to create ONNX Runtime CPU session for \(modelURL.lastPathComponent).")
        }
        return loaded
    }

    public func resetTilawaStates() {
        ortManager.resetTilawaStates()
    }

    public func inferTilawaLe(fbankWindowsLe: Data, windowCount: Int) -> (logitsLe: Data, frames: Int)? {
        let requiredBytes = windowCount * 45 * 80 * MemoryLayout<Float>.size
        guard windowCount > 0, fbankWindowsLe.count >= requiredBytes, ortManager.isTilawaLoaded else {
            return nil
        }
        guard let result = ortManager.runTilawaWindowsData(fbankWindowsLe, windowCount: windowCount) else {
            setLastError("Tilawa ONNX inference returned no logits for \(windowCount) window(s).")
            return nil
        }
        return (result.logProbsData, max(1, result.frames))
    }

    public func loadJudge(modelURL: URL) -> Bool {
        guard BayaanOrtSessionManager.isAvailable else {
            setLastError("ONNX Runtime C API is unavailable.")
            return false
        }
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            setLastError("Second-look judge model file is missing (\(modelURL.lastPathComponent)).")
            return false
        }
        let loaded = ortManager.loadJudge(atPath: modelURL.path)
        if !loaded {
            setLastError("Failed to create ONNX Runtime CPU session for \(modelURL.lastPathComponent).")
        }
        return loaded
    }

    public func inferJudgeLe(fbankFeaturesLe: Data, frames: Int) -> (logProbsLe: Data, outputFrames: Int)? {
        let requiredBytes = frames * 80 * MemoryLayout<Float>.size
        guard frames > 0, fbankFeaturesLe.count >= requiredBytes, ortManager.isJudgeLoaded else {
            return nil
        }
        guard let result = ortManager.runJudgeFeaturesData(fbankFeaturesLe, frames: frames) else {
            return nil
        }
        return (result.logProbsData, max(1, result.frames))
    }

    public func scheduleIdleUnload(afterSeconds seconds: TimeInterval) {
        ortManager.scheduleIdleUnload(afterSeconds: seconds)
    }

    public func handleMemoryWarning() {
        ortManager.handleMemoryWarning()
    }

    public func close() {
        ortManager.close()
    }
}

// MARK: - Generic Multi-Tensor ORT Runtime for Tilawa v5 (`tilawa-embedded.js`)

private final class BayaanOrtRawSessionBox: TilawaOrtRawSessionHandle, @unchecked Sendable {
    private let session: BayaanOrtRawSession

    init(session: BayaanOrtRawSession) {
        self.session = session
    }

    func run(feeds: [TilawaOrtTensorValue]) throws -> [TilawaOrtTensorValue] {
        let objcFeeds = feeds.map { feed in
            BayaanOrtTensor(
                name: feed.name,
                elementType: feed.elementType,
                dims: feed.dims.map { NSNumber(value: $0) },
                data: feed.data
            )
        }
        let outputs = try session.run(withFeeds: objcFeeds)
        return outputs.map { out in
            TilawaOrtTensorValue(
                name: out.name,
                elementType: out.elementType,
                dims: out.dims.map { $0.int64Value },
                data: out.data
            )
        }
    }

    func close() {
        session.close()
    }
}

extension OnnxIosInferenceBackend: TilawaOrtRuntime {
    public var isRawOrtAvailable: Bool {
        BayaanOrtSessionManager.isAvailable
    }

    public func openRawSession(modelURL: URL, intraOpThreads: Int) throws -> any TilawaOrtRawSessionHandle {
        guard BayaanOrtSessionManager.isAvailable else {
            throw TilawaV5EngineError.runtimeError("ONNX Runtime C API is unavailable.")
        }
        let session = try BayaanOrtRawSession(
            modelPath: modelURL.path,
            intraOpThreads: Int32(min(2, max(1, intraOpThreads)))
        )
        return BayaanOrtRawSessionBox(session: session)
    }
}
