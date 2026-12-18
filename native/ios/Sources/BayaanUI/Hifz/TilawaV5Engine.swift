import BayaanCoreModels
import Foundation
import JavaScriptCore
import os

// MARK: - Generic Multi-Tensor ORT Runtime Seam (Implemented by `OnnxIosInferenceBackend`, Mockable in Tests)

public struct TilawaOrtTensorValue: Sendable {
    public let name: String
    /// `"float32"`, `"int64"`, `"int32"`, or `"uint8"`.
    public let elementType: String
    public let dims: [Int64]
    public let data: Data

    public init(name: String, elementType: String, dims: [Int64], data: Data) {
        self.name = name
        self.elementType = elementType
        self.dims = dims
        self.data = data
    }
}

public protocol TilawaOrtRawSessionHandle: AnyObject, Sendable {
    func run(feeds: [TilawaOrtTensorValue]) throws -> [TilawaOrtTensorValue]
    func close()
}

public protocol TilawaOrtRuntime: AnyObject, Sendable {
    var isRawOrtAvailable: Bool { get }
    func openRawSession(modelURL: URL, intraOpThreads: Int) throws -> any TilawaOrtRawSessionHandle
}

// MARK: - Typed Tilawa v5 Events (Decoded from `tilawa-embedded.js`)

public struct TilawaV5WordRef: Codable, Hashable, Sendable {
    public let surah: Int
    public let ayah: Int
    /// 1-based word number in Tilawa's `ref-v3.json`.
    public let word: Int

    public var word0Based: UInt16 {
        UInt16(max(0, word - 1))
    }

    public var word1Based: UInt16 {
        UInt16(max(1, word))
    }
}

public struct TilawaV5PositionCandidate: Codable, Hashable, Sendable {
    public let word: TilawaV5WordRef
    public let confidence: Double
}

public struct TilawaV5Relocation: Codable, Hashable, Sendable {
    public let from: TilawaV5WordRef
    public let to: TilawaV5WordRef
}

public struct TilawaV5PositionEvent: Codable, Hashable, Sendable {
    public let type: String
    public let timeMs: Double
    /// `"locked"`, `"acquiring"`, `"lost"`, or `"ambiguous"`.
    public let state: String
    public let observed: [TilawaV5PositionCandidate]
    public let relocated: TilawaV5Relocation?
    public let withdrawn: [TilawaV5WordRef]?
}

public struct TilawaV5MaddDetail: Codable, Hashable, Sendable {
    public struct ExpectedRange: Codable, Hashable, Sendable {
        public let min: Double
        public let max: Double
    }
    public let held: Double
    public let expected: ExpectedRange
    public let direction: String
    public let rule: String
}

public struct TilawaV5CheckerEvent: Codable, Hashable, Sendable {
    public let type: String
    public let id: String
    public let timeMs: Double
    /// `"suspected"`, `"confirmed"`, `"resolved"`, or `"uncertain"`.
    public let state: String
    public let errorClass: String
    public let location: TilawaV5WordRef
    public let confidence: Double
    public let expected: String?
    public let observed: String?
    public let madd: TilawaV5MaddDetail?
    public let due: Bool?
}

public enum TilawaV5Event: Sendable {
    case position(TilawaV5PositionEvent)
    case checker(TilawaV5CheckerEvent)
}

public enum TilawaV5EngineError: Error, LocalizedError, Sendable {
    case embeddedScriptMissing
    case jsContextUnavailable
    case runtimeError(String)
    case notLoaded

    public var errorDescription: String? {
        switch self {
        case .embeddedScriptMissing:
            return "Bundled tilawa-embedded.js resource is missing."
        case .jsContextUnavailable:
            return "Failed to initialize JavaScriptCore context for Tilawa v5."
        case let .runtimeError(message):
            return message
        case .notLoaded:
            return "Tilawa v5 engine is not loaded."
        }
    }
}

// MARK: - Embedded Tilawa v5 Engine (Official `tilawa-embedded.js` on Apple `JavaScriptCore` + Shared ORT)

private let tilawaFreeRawBuffer: JSTypedArrayBytesDeallocator = { bytes, _ in
    free(bytes)
}

/// Runs official `@tilawa/core@2.5.1` (`tilawa-embedded.js`) inside Apple's OS `JavaScriptCore`
/// on a dedicated serial background queue, bridged directly via raw `ArrayBuffer` pointers to
/// Bayaan's existing `onnxruntime.xcframework` (`BayaanOrtRawSession`).
///
/// Guarantees:
/// - Zero duplicate ONNX Runtime binaries.
/// - `telemetry: false` always enforced (zero network traffic).
/// - All 10 acoustic heads + V5 word verifier (`tilawa-v5-word-microscope-int8`) supported.
/// - Same 1-line `phraseCut = 0;` post-basmala recovery patch as React Native.
public final class TilawaV5Engine: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.bayaan.app", category: "TilawaV5Engine")

    private let runtime: any TilawaOrtRuntime
    private let queue = DispatchQueue(label: "com.bayaan.tilawa.v5.engine", qos: .userInitiated)
    private let decoder = JSONDecoder()

    // Owned strictly by `queue`.
    private var vm: JSVirtualMachine?
    private var ctx: JSContext?
    private var sessions: [Int: any TilawaOrtRawSessionHandle] = [:]
    private var nextSessionId: Int = 1
    private var loadedModelURL: URL?
    private var loadedVerifierURL: URL?
    private var loadedReferenceURL: URL?
    private var loadedTier: TilawaV5Tier?
    private var wordCounts: [String: UInt16] = [:]
    private var activeEventHandler: (@Sendable (TilawaV5Event) -> Void)?

    public init(runtime: any TilawaOrtRuntime) {
        self.runtime = runtime
    }

    deinit {
        let sessionsToClose = sessions.values
        sessions.removeAll()
        for s in sessionsToClose {
            s.close()
        }
    }

    public static func embeddedScriptURL() -> URL? {
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: "tilawa-embedded", withExtension: "js") {
            return url
        }
        #endif
        if let url = Bundle.main.url(forResource: "tilawa-embedded", withExtension: "js") {
            return url
        }
        return nil
    }

    public var isLoaded: Bool {
        queue.sync { ctx != nil && loadedTier != nil }
    }

    public func wordCount(surah: UInt16, ayah: UInt16) -> UInt16 {
        queue.sync { wordCounts["\(surah):\(ayah)"] ?? 0 }
    }

    /// Loads `tilawa-embedded.js`, `ref-v3.json`, the RAM-tiered v3 streaming model, and the
    /// V5 word verifier into `JavaScriptCore` on the dedicated serial background queue.
    public func load(
        tier: TilawaV5Tier,
        modelURL: URL,
        verifierURL: URL?,
        referenceURL: URL,
        intraOpThreads: Int = 2,
        scriptURL: URL? = nil
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: TilawaV5EngineError.notLoaded)
                    return
                }
                do {
                    try self.loadOnQueue(
                        tier: tier,
                        modelURL: modelURL,
                        verifierURL: verifierURL,
                        referenceURL: referenceURL,
                        intraOpThreads: intraOpThreads,
                        scriptURL: scriptURL
                    )
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Starts a fresh free-recitation session with optional Tashkeel (Beta) / Tajweed (Alpha) classes.
    public func startFreeRecitation(
        pronunciationClasses: [String]?,
        onEvent: @escaping @Sendable (TilawaV5Event) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: TilawaV5EngineError.notLoaded)
                    return
                }
                do {
                    try self.startFreeRecitationOnQueue(
                        pronunciationClasses: pronunciationClasses,
                        onEvent: onEvent
                    )
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Enqueues 16 kHz mono signed 16-bit Little-Endian PCM samples onto the engine's serial queue
    /// in strict FIFO order without allocating per-chunk Swift Tasks.
    public nonisolated func enqueueAudio(pcmInt16Le: Data, sampleRate: Int = 16_000) {
        guard !pcmInt16Le.isEmpty else { return }
        queue.async { [weak self] in
            guard let self else { return }
            do {
                try self.pushAudioOnQueue(pcmInt16Le: pcmInt16Le, sampleRate: sampleRate)
            } catch {
                Self.logger.error("Tilawa v5 pushAudio error: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Feeds 16 kHz mono signed 16-bit Little-Endian PCM samples into the active Tilawa v5 session.
    public func pushAudio(pcmInt16Le: Data, sampleRate: Int = 16_000) async throws {
        guard !pcmInt16Le.isEmpty else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                do {
                    try self.pushAudioOnQueue(pcmInt16Le: pcmInt16Le, sampleRate: sampleRate)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Ends the active session, flushing final trailing audio and emitting any final checker verdicts.
    public func endSession() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                self?.endSessionOnQueue()
                continuation.resume()
            }
        }
    }

    /// Releases JS context and all native ORT sessions (both acoustic model and V5 verifier).
    public func dispose() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                self?.disposeOnQueue()
                continuation.resume()
            }
        }
    }

    // MARK: - Queue-Isolated Implementation

    private func loadOnQueue(
        tier: TilawaV5Tier,
        modelURL: URL,
        verifierURL: URL?,
        referenceURL: URL,
        intraOpThreads: Int,
        scriptURL: URL?
    ) throws {
        if ctx != nil,
           loadedTier == tier,
           loadedModelURL == modelURL,
           loadedVerifierURL == verifierURL,
           loadedReferenceURL == referenceURL {
            return
        }

        disposeOnQueue()

        guard let resolvedScriptURL = scriptURL ?? Self.embeddedScriptURL(),
              let scriptSource = try? String(contentsOf: resolvedScriptURL, encoding: .utf8),
              !scriptSource.isEmpty
        else {
            throw TilawaV5EngineError.embeddedScriptMissing
        }

        // Index ayah word counts once from ref-v3.json so UI word totals match Tilawa 1:1.
        let refText = try String(contentsOf: referenceURL, encoding: .utf8)
        self.wordCounts = Self.parseReferenceWordCounts(refText)

        guard let newVM = JSVirtualMachine(), let newCtx = JSContext(virtualMachine: newVM) else {
            throw TilawaV5EngineError.jsContextUnavailable
        }

        var lastJsException: String?
        newCtx.exceptionHandler = { _, exception in
            let msg = exception?.toString() ?? "Unknown JS exception"
            lastJsException = msg
            Self.logger.error("Tilawa v5 JS exception: \(msg, privacy: .public)")
        }

        // Minimal polyfills for bare JSContext (timers are unused with telemetry: false, but
        // providing clean stubs guarantees zero ReferenceError).
        newCtx.evaluateScript("""
        globalThis.console = {
          log: function() {},
          info: function() {},
          warn: function() {},
          error: function() {},
          debug: function() {}
        };
        globalThis.setTimeout = function() { return 0; };
        globalThis.clearTimeout = function() {};
        globalThis.setInterval = function() { return 0; };
        globalThis.clearInterval = function() {};
        """)

        // Install native host bridge backed directly by Bayaan's single onnxruntime.xcframework.
        let hostObj = JSValue(newObjectIn: newCtx)!
        hostObj.setObject("ios", forKeyedSubscript: "platform" as NSString)
        hostObj.setObject("bayaan-ios", forKeyedSubscript: "app" as NSString)
        hostObj.setObject("onnxruntime-ios", forKeyedSubscript: "backend" as NSString)

        let loadTextBlock: @convention(block) (JSValue) -> String = { _ in
            return refText
        }
        hostObj.setObject(loadTextBlock, forKeyedSubscript: "loadText" as NSString)

        let loadModelBlock: @convention(block) (JSValue) -> JSValue = { [weak self] fileVal in
            guard let self, let currentCtx = JSContext.current() else {
                return JSValue(undefinedIn: JSContext.current())
            }
            let key = fileVal.forProperty("key")?.toString() ?? ""
            let requestedThreads = Int(fileVal.forProperty("threads")?.toInt32() ?? Int32(intraOpThreads))
            let isVerifier = key.contains("microscope") || key.contains("verifier")
            let targetURL: URL
            let threads: Int
            if isVerifier {
                guard let vURL = verifierURL else {
                    currentCtx.exception = JSValue(newErrorFromMessage: "V5 word verifier URL not provided", in: currentCtx)
                    return JSValue(undefinedIn: currentCtx)
                }
                targetURL = vURL
                threads = 1
            } else {
                targetURL = modelURL
                threads = max(1, min(requestedThreads, 2))
            }
            do {
                let handle = try self.runtime.openRawSession(modelURL: targetURL, intraOpThreads: threads)
                let sessionId = self.nextSessionId
                self.nextSessionId += 1
                self.sessions[sessionId] = handle
                return JSValue(int32: Int32(sessionId), in: currentCtx)
            } catch {
                currentCtx.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: currentCtx)
                return JSValue(undefinedIn: currentCtx)
            }
        }
        hostObj.setObject(loadModelBlock, forKeyedSubscript: "loadModel" as NSString)

        let runBlock: @convention(block) (JSValue, JSValue) -> JSValue = { [weak self] handleVal, feedsVal in
            guard let self, let currentCtx = JSContext.current() else {
                return JSValue(undefinedIn: JSContext.current())
            }
            let sessionId = Int(handleVal.toInt32())
            guard let handle = self.sessions[sessionId] else {
                currentCtx.exception = JSValue(newErrorFromMessage: "Invalid ORT session handle \(sessionId)", in: currentCtx)
                return JSValue(undefinedIn: currentCtx)
            }

            let ctxRef = currentCtx.jsGlobalContextRef!
            let feedCount = Int(feedsVal.forProperty("length")?.toInt32() ?? 0)
            var nativeFeeds: [TilawaOrtTensorValue] = []
            nativeFeeds.reserveCapacity(feedCount)

            for i in 0..<feedCount {
                guard let item = feedsVal.atIndex(i) else { continue }
                let name = item.forProperty("name")?.toString() ?? ""
                let typeStr = item.forProperty("type")?.toString() ?? "float32"
                let dimsArr = (item.forProperty("dims")?.toArray() as? [NSNumber])?.map { $0.int64Value } ?? []
                let dataVal = item.forProperty("data")
                var data = Data()
                if let dv = dataVal, !dv.isUndefined, !dv.isNull {
                    var exc: JSValueRef?
                    if let objRef = JSValueToObject(ctxRef, dv.jsValueRef, &exc), exc == nil {
                        let byteLen = JSObjectGetArrayBufferByteLength(ctxRef, objRef, &exc)
                        if exc == nil, byteLen > 0, let ptr = JSObjectGetArrayBufferBytesPtr(ctxRef, objRef, &exc), exc == nil {
                            data = Data(bytes: ptr, count: byteLen)
                        }
                    }
                }
                nativeFeeds.append(TilawaOrtTensorValue(name: name, elementType: typeStr, dims: dimsArr, data: data))
            }

            do {
                let outputs = try handle.run(feeds: nativeFeeds)
                let jsArray = JSValue(newArrayIn: currentCtx)!
                for (idx, out) in outputs.enumerated() {
                    let obj = JSValue(newObjectIn: currentCtx)!
                    obj.setObject(out.name, forKeyedSubscript: "name" as NSString)
                    obj.setObject(out.elementType, forKeyedSubscript: "type" as NSString)
                    obj.setObject(out.dims.map { NSNumber(value: $0) }, forKeyedSubscript: "dims" as NSString)

                    let byteCount = out.data.count
                    let allocSize = max(1, byteCount)
                    guard let rawBuf = malloc(allocSize) else {
                        throw TilawaV5EngineError.runtimeError("Out of memory allocating \(allocSize)B ORT output buffer")
                    }
                    if byteCount > 0 {
                        out.data.copyBytes(to: rawBuf.assumingMemoryBound(to: UInt8.self), count: byteCount)
                    }
                    var exc: JSValueRef?
                    guard let abRef = JSObjectMakeArrayBufferWithBytesNoCopy(
                        ctxRef,
                        rawBuf,
                        byteCount,
                        tilawaFreeRawBuffer,
                        nil,
                        &exc
                    ), exc == nil else {
                        free(rawBuf)
                        throw TilawaV5EngineError.runtimeError("Failed to create ArrayBuffer for ORT output \(out.name)")
                    }
                    obj.setObject(JSValue(jsValueRef: abRef, in: currentCtx), forKeyedSubscript: "data" as NSString)
                    jsArray.setObject(obj, atIndexedSubscript: idx)
                }
                return jsArray
            } catch {
                currentCtx.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: currentCtx)
                return JSValue(undefinedIn: currentCtx)
            }
        }
        hostObj.setObject(runBlock, forKeyedSubscript: "run" as NSString)

        let releaseBlock: @convention(block) (JSValue) -> Void = { [weak self] handleVal in
            guard let self else { return }
            let sessionId = Int(handleVal.toInt32())
            if let handle = self.sessions.removeValue(forKey: sessionId) {
                handle.close()
            }
        }
        hostObj.setObject(releaseBlock, forKeyedSubscript: "release" as NSString)

        newCtx.setObject(hostObj, forKeyedSubscript: "__bayaanHost" as NSString)

        // Evaluate official tilawa-embedded.js bundle + thin Bayaan session shim.
        newCtx.evaluateScript(scriptSource, withSourceURL: resolvedScriptURL)
        if let err = lastJsException {
            throw TilawaV5EngineError.runtimeError("Failed to evaluate tilawa-embedded.js: \(err)")
        }

        newCtx.evaluateScript("""
        globalThis.__bayaan = {
          tilawa: null,
          session: null,
          unsub: null,
          init: function(tier, threads, onDone) {
            Tilawa.create({ tier: tier, threads: threads, telemetry: false }, globalThis.__bayaanHost)
              .then(function(t) {
                globalThis.__bayaan.tilawa = t;
                onDone(null);
              })
              .catch(function(e) {
                onDone(String(e && e.stack ? e.stack : e));
              });
          },
          start: function(pronClasses, onEvent) {
            if (this.unsub) { this.unsub(); this.unsub = null; }
            if (this.session) { this.session.dispose(); this.session = null; }
            var policy = {
              confirm: { after: 'next-word' },
              minConfidence: 0.6,
              countSelfCorrections: false,
              pronunciation: (Array.isArray(pronClasses) && pronClasses.length > 0)
                ? { classes: pronClasses }
                : false
            };
            this.session = this.tilawa.startFreeRecitation(policy);
            this.unsub = this.session.subscribe(function(e) {
              if (e && (e.type === 'position' || e.type === 'checker')) {
                onEvent(JSON.stringify(e));
              }
            });
          },
          push: function(samples, sampleRate, onDone) {
            if (!this.session) { onDone(null); return; }
            this.session.pushAudio(samples, sampleRate)
              .then(function() { onDone(null); })
              .catch(function(e) { onDone(String(e && e.message ? e.message : e)); });
          },
          end: function(onDone) {
            if (!this.session) { onDone(null); return; }
            this.session.end()
              .then(function() { onDone(null); })
              .catch(function(e) { onDone(String(e && e.message ? e.message : e)); });
          },
          dispose: function(onDone) {
            if (this.unsub) { this.unsub(); this.unsub = null; }
            if (this.session) { this.session.dispose(); this.session = null; }
            if (!this.tilawa) { onDone(null); return; }
            var t = this.tilawa;
            this.tilawa = null;
            t.dispose()
              .then(function() { onDone(null); })
              .catch(function(e) { onDone(String(e && e.message ? e.message : e)); });
          }
        };
        """)

        if let err = lastJsException {
            throw TilawaV5EngineError.runtimeError("Failed to install Tilawa shim: \(err)")
        }

        // Invoke Tilawa.create({ tier, threads, telemetry: false }, host).
        // Because all host methods return synchronously, JSC drains Promises before invokeMethod returns.
        var initError: String?
        var initCompleted = false
        let onInitDone: @convention(block) (JSValue) -> Void = { errVal in
            initCompleted = true
            if !errVal.isNull && !errVal.isUndefined {
                initError = errVal.toString()
            }
        }
        guard let bridge = newCtx.objectForKeyedSubscript("__bayaan") else {
            throw TilawaV5EngineError.runtimeError("Missing __bayaan bridge object")
        }
        bridge.invokeMethod("init", withArguments: [
            tier.rawValue,
            max(1, min(intraOpThreads, 2)),
            unsafeBitCast(onInitDone, to: AnyObject.self),
        ])

        if let err = initError ?? lastJsException {
            disposePartial(sessions: &sessions)
            throw TilawaV5EngineError.runtimeError(err)
        }
        guard initCompleted else {
            disposePartial(sessions: &sessions)
            throw TilawaV5EngineError.runtimeError("Tilawa.create did not settle synchronously")
        }

        self.vm = newVM
        self.ctx = newCtx
        self.loadedTier = tier
        self.loadedModelURL = modelURL
        self.loadedVerifierURL = verifierURL
        self.loadedReferenceURL = referenceURL
    }

    private func startFreeRecitationOnQueue(
        pronunciationClasses: [String]?,
        onEvent: @escaping @Sendable (TilawaV5Event) -> Void
    ) throws {
        guard let ctx, let bridge = ctx.objectForKeyedSubscript("__bayaan") else {
            throw TilawaV5EngineError.notLoaded
        }
        self.activeEventHandler = onEvent
        let onRawEvent: @convention(block) (String) -> Void = { [weak self] jsonStr in
            guard let self, let handler = self.activeEventHandler else { return }
            guard let data = jsonStr.data(using: .utf8) else { return }
            if jsonStr.contains("\"type\":\"position\"") {
                if let pos = try? self.decoder.decode(TilawaV5PositionEvent.self, from: data) {
                    handler(.position(pos))
                }
            } else if jsonStr.contains("\"type\":\"checker\"") {
                if let chk = try? self.decoder.decode(TilawaV5CheckerEvent.self, from: data) {
                    handler(.checker(chk))
                }
            }
        }
        let classesArg: Any = pronunciationClasses ?? NSNull()
        bridge.invokeMethod("start", withArguments: [
            classesArg,
            unsafeBitCast(onRawEvent, to: AnyObject.self),
        ])
    }

    private func pushAudioOnQueue(pcmInt16Le: Data, sampleRate: Int) throws {
        guard let ctx, let ctxRef = ctx.jsGlobalContextRef,
              let bridge = ctx.objectForKeyedSubscript("__bayaan")
        else {
            return
        }
        let sampleCount = pcmInt16Le.count / MemoryLayout<Int16>.size
        guard sampleCount > 0 else { return }

        let byteCount = sampleCount * MemoryLayout<Float>.size
        guard let floatBuf = malloc(byteCount) else {
            throw TilawaV5EngineError.runtimeError("Out of memory allocating PCM float buffer")
        }
        let dst = floatBuf.assumingMemoryBound(to: Float.self)
        pcmInt16Le.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self)
            let scale: Float = 1.0 / 32768.0
            for i in 0..<sampleCount {
                dst[i] = Float(Int16(littleEndian: src[i])) * scale
            }
        }

        var exc: JSValueRef?
        guard let typedArrayRef = JSObjectMakeTypedArrayWithBytesNoCopy(
            ctxRef,
            kJSTypedArrayTypeFloat32Array,
            floatBuf,
            byteCount,
            tilawaFreeRawBuffer,
            nil,
            &exc
        ), exc == nil, let jsSamples = JSValue(jsValueRef: typedArrayRef, in: ctx) else {
            free(floatBuf)
            throw TilawaV5EngineError.runtimeError("Failed to create Float32Array for audio chunk")
        }

        var pushError: String?
        let onDone: @convention(block) (JSValue) -> Void = { errVal in
            if !errVal.isNull && !errVal.isUndefined {
                pushError = errVal.toString()
            }
        }
        bridge.invokeMethod("push", withArguments: [
            jsSamples,
            sampleRate,
            unsafeBitCast(onDone, to: AnyObject.self),
        ])
        if let pushError {
            throw TilawaV5EngineError.runtimeError(pushError)
        }
    }

    private func endSessionOnQueue() {
        guard let ctx, let bridge = ctx.objectForKeyedSubscript("__bayaan") else { return }
        let onDone: @convention(block) (JSValue) -> Void = { _ in }
        bridge.invokeMethod("end", withArguments: [
            unsafeBitCast(onDone, to: AnyObject.self),
        ])
    }

    private func disposeOnQueue() {
        activeEventHandler = nil
        if let ctx, let bridge = ctx.objectForKeyedSubscript("__bayaan") {
            let onDone: @convention(block) (JSValue) -> Void = { _ in }
            bridge.invokeMethod("dispose", withArguments: [
                unsafeBitCast(onDone, to: AnyObject.self),
            ])
        }
        disposePartial(sessions: &sessions)
        ctx = nil
        vm = nil
        loadedTier = nil
        loadedModelURL = nil
        loadedVerifierURL = nil
        loadedReferenceURL = nil
    }

    private func disposePartial(sessions: inout [Int: any TilawaOrtRawSessionHandle]) {
        let handles = Array(sessions.values)
        sessions.removeAll(keepingCapacity: false)
        for handle in handles {
            handle.close()
        }
    }

    private struct MinimalRefFile: Decodable {
        struct Ayah: Decodable {
            let s: UInt16
            let a: UInt16
            let w: [String]
        }
        let ayahs: [Ayah]
    }

    private static func parseReferenceWordCounts(_ refJson: String) -> [String: UInt16] {
        guard let data = refJson.data(using: .utf8),
              let parsed = try? JSONDecoder().decode(MinimalRefFile.self, from: data)
        else {
            return [:]
        }
        var map: [String: UInt16] = [:]
        map.reserveCapacity(parsed.ayahs.count)
        for a in parsed.ayahs {
            map["\(a.s):\(a.a)"] = UInt16(a.w.count)
        }
        return map
    }
}
