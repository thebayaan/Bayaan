import AVFoundation
import BayaanCoreModels
import Foundation

public enum HifzAudioCaptureError: Error, LocalizedError, Sendable {
    case permissionDenied
    case invalidHardwareFormat
    case converterUnavailable
    case engineStartFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Allow microphone access for Bayaan in Settings."
        case .invalidHardwareFormat:
            return "Audio input device is unavailable."
        case .converterUnavailable:
            return "Unable to configure 16 kHz mono audio resampler."
        case let .engineStartFailed(msg):
            return "Audio engine failed to start: \(msg)"
        }
    }
}

/// Hardware audio-capture lifecycle notifications forwarded to Rust `FfiHifzEngine`.
public enum AudioCaptureEvent: Equatable, Sendable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool, micResumed: Bool)
    case routeChanged(micResumed: Bool)
    case mediaServicesReset(micResumed: Bool)
    case engineStopped(reason: String)
}

/// Live 16 kHz mono packed Little-Endian `Int16` PCM capture seam (`FFI_SPEC.md` §1.2 Hot Path 2).
///
/// STRICT OFFLINE PRIVACY GUARANTEE:
/// - Zero disk writes of captured microphone audio.
/// - Zero network transmission or telemetry/Sentry logging of user recordings.
/// - Audio stays strictly in transient RAM buffers fed directly to Rust `FfiHifzEngine`.
public protocol AudioCaptureSource: AnyObject, Sendable {
    func hasPermission() -> Bool
    func requestPermission() async -> Bool
    func startCapture(
        onChunkLe: @escaping @Sendable (Data) -> Void,
        onEvent: @escaping @Sendable (AudioCaptureEvent) -> Void
    ) throws
    func stopCapture()
}

#if os(iOS)
/// Production iOS `AVAudioEngine` microphone capture emitting contiguous packed Little-Endian
/// `Int16` `Data` chunks at 16 kHz mono with zero intermediate `[Int16]` array copies.
///
/// Integrates with M1's `BayaanAudioSessionCoordinator` (`set_mic_active(true/false)`),
/// handles `AVAudioSession` interruptions, route changes, and media service resets, and
/// enables haptics during recording (`setAllowHapticsAndSystemSoundsDuringRecording(true)`).
public final class HifzAudioCapture: AudioCaptureSource, @unchecked Sendable {
    public static let targetSampleRate: Double = 16_000
    public static let tapBufferFrames: AVAudioFrameCount = 2_048

    private let lock = NSLock()
    /// One rebuild of the engine at a time: a new device can report a route and a configuration change.
    private let restartLock = NSRecursiveLock()
    private let recoveryQueue = DispatchQueue(label: "com.bayaan.hifz.capture-recovery")
    private var engine: AVAudioEngine?
    private var configurationObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var resetObserver: NSObjectProtocol?
    private var chunkHandler: (@Sendable (Data) -> Void)?
    private var eventHandler: (@Sendable (AudioCaptureEvent) -> Void)?
    private var isCapturing = false
    private var isPausedForInterruption = false
    /// Changes at every stop, so a rebuild that outlives its take never leaves a microphone open.
    private var captureGeneration: UInt64 = 0

    public init() {}

    deinit {
        stopCapture()
    }

    public func hasPermission() -> Bool {
        if #available(iOS 17.0, *) {
            return AVAudioApplication.shared.recordPermission == .granted
        } else {
            return AVAudioSession.sharedInstance().recordPermission == .granted
        }
    }

    public func requestPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        } else {
            return await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    public func startCapture(
        onChunkLe: @escaping @Sendable (Data) -> Void,
        onEvent: @escaping @Sendable (AudioCaptureEvent) -> Void
    ) throws {
        guard hasPermission() else {
            throw HifzAudioCaptureError.permissionDenied
        }

        stopCapture()

        let session = AVAudioSession.sharedInstance()
        do {
            try configureAudioSession(session)
        } catch {
            throw HifzAudioCaptureError.engineStartFailed(error.localizedDescription)
        }

        let audioEngine = try buildAndStartEngine(onChunkLe: onChunkLe)

        lock.withLock {
            self.engine = audioEngine
            self.chunkHandler = onChunkLe
            self.eventHandler = onEvent
            self.isCapturing = true
            self.isPausedForInterruption = false

            self.interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: session,
                queue: nil
            ) { [weak self] notification in
                self?.handleInterruption(notification)
            }

            self.routeObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: session,
                queue: nil
            ) { [weak self] notification in
                self?.handleRouteChange(notification)
            }

            self.resetObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: session,
                queue: nil
            ) { [weak self] _ in
                self?.handleMediaServicesReset()
            }
        }
        observeConfigurationChanges(of: audioEngine)
    }

    public func stopCapture() {
        let (activeEngine, observers) = lock.withLock { () -> (AVAudioEngine?, [NSObjectProtocol]) in
            defer {
                captureGeneration &+= 1
                engine = nil
                configurationObserver = nil
                interruptionObserver = nil
                routeObserver = nil
                resetObserver = nil
                chunkHandler = nil
                eventHandler = nil
                isCapturing = false
                isPausedForInterruption = false
            }
            let installed = [configurationObserver, interruptionObserver, routeObserver, resetObserver]
            return (engine, installed.compactMap { $0 })
        }

        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        if let activeEngine {
            activeEngine.inputNode.removeTap(onBus: 0)
            activeEngine.stop()
        }
    }

    // MARK: - Private Engine Construction & Interruption Recovery

    private func configureAudioSession(_ session: AVAudioSession) throws {
        // Avoid redundant `setCategory` notifications when `BayaanAudioSessionCoordinator.setMicActive(true)`
        // already configured `.playAndRecord` + `.default`.
        if session.category != .playAndRecord || session.mode != .default {
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetoothHFP]
            )
        }
        // No preferred sample rate: it would stay on the shared session for later playback, and the tap
        // resamples from whatever rate the hardware runs at.
        try? session.setPreferredIOBufferDuration(0.04)
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
    }

    private func buildAndStartEngine(onChunkLe: @escaping @Sendable (Data) -> Void) throws -> AVAudioEngine {
        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw HifzAudioCaptureError.invalidHardwareFormat
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Self.targetSampleRate,
            channels: 1,
            interleaved: true
        ) else {
            throw HifzAudioCaptureError.converterUnavailable
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw HifzAudioCaptureError.converterUnavailable
        }
        // Prevent prime-frame stalling on live streaming tap buffers (especially 48 kHz -> 16 kHz).
        converter.primeMethod = .none

        let ratio = Self.targetSampleRate / inputFormat.sampleRate
        inputNode.installTap(onBus: 0, bufferSize: Self.tapBufferFrames, format: inputFormat) { buffer, _ in
            guard buffer.frameLength > 0 else { return }
            let outCapacity = max(
                AVAudioFrameCount(64),
                AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
            )
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                return
            }

            var provided = false
            var pcmLeData = Data()
            pcmLeData.reserveCapacity(Int(outCapacity) * MemoryLayout<Int16>.size)

            // Drain all converted 16 kHz frames for this hardware buffer (`.inputRanDry` is normal
            // once `buffer` has been consumed by the resampler and MUST NOT stall or drop frames).
            var passCount = 0
            while passCount < 4 {
                passCount += 1
                outBuffer.frameLength = 0
                var convError: NSError?
                let status = converter.convert(to: outBuffer, error: &convError) { _, outStatus in
                    if provided {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    provided = true
                    outStatus.pointee = .haveData
                    return buffer
                }

                if status == .error || convError != nil {
                    converter.reset()
                    break
                }

                if outBuffer.frameLength > 0, let ptr = outBuffer.int16ChannelData?[0] {
                    let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
                    let rawBytes = UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self)
                    pcmLeData.append(rawBytes, count: byteCount)
                }

                if status != .haveData || outBuffer.frameLength == 0 {
                    break
                }
            }

            if !pcmLeData.isEmpty {
                onChunkLe(pcmLeData)
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            throw HifzAudioCaptureError.engineStartFailed(error.localizedDescription)
        }
        return audioEngine
    }

    private func handleInterruption(_ notification: Notification) {
        guard let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw)
        else {
            return
        }

        switch type {
        case .began:
            let (activeEngine, handler) = lock.withLock { () -> (AVAudioEngine?, (@Sendable (AudioCaptureEvent) -> Void)?) in
                guard isCapturing else { return (nil, nil) }
                isPausedForInterruption = true
                return (engine, eventHandler)
            }
            activeEngine?.pause()
            handler?(.interruptionBegan)

        case .ended:
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume)
            let (wasCapturing, chunkCb, eventCb) = lock.withLock {
                () -> (Bool, (@Sendable (Data) -> Void)?, (@Sendable (AudioCaptureEvent) -> Void)?) in
                isPausedForInterruption = false
                return (isCapturing, chunkHandler, eventHandler)
            }
            guard wasCapturing else { return }

            // iOS may leave out `.shouldResume`, so the microphone is tried either way, and the take
            // ends only if it does not open (`services/recitation/sessionRunner.ts::resume`).
            var resumed = false
            if let chunkCb {
                resumed = restartEngineAfterSystemEvent(onChunkLe: chunkCb)
            }
            eventCb?(.interruptionEnded(shouldResume: shouldResume, micResumed: resumed))

        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw)
        else {
            return
        }
        // Only restart on genuine physical/wireless device plug/unplug. Never restart on
        // `.categoryChange`, which would re-enter `setCategory(.playAndRecord)` in an infinite loop.
        guard reason == .oldDeviceUnavailable || reason == .newDeviceAvailable else {
            return
        }

        let (active, paused, chunkCb, eventCb) = lock.withLock {
            () -> (Bool, Bool, (@Sendable (Data) -> Void)?, (@Sendable (AudioCaptureEvent) -> Void)?) in
            return (isCapturing, isPausedForInterruption, chunkHandler, eventHandler)
        }
        guard active, !paused, let chunkCb else { return }

        let resumed = restartEngineAfterSystemEvent(onChunkLe: chunkCb)
        eventCb?(.routeChanged(micResumed: resumed))
    }

    private func handleMediaServicesReset() {
        let (active, chunkCb, eventCb) = lock.withLock {
            () -> (Bool, (@Sendable (Data) -> Void)?, (@Sendable (AudioCaptureEvent) -> Void)?) in
            return (isCapturing, chunkHandler, eventHandler)
        }
        guard active, let chunkCb else { return }

        let resumed = restartEngineAfterSystemEvent(onChunkLe: chunkCb)
        eventCb?(.mediaServicesReset(micResumed: resumed))
    }

    /// The engine stops itself when the hardware's sample rate or channel count changes, and says so
    /// only with this notification.
    private func observeConfigurationChanges(of observed: AVAudioEngine) {
        let id = ObjectIdentifier(observed)
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: observed,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            // Not on the posting thread, where releasing the engine can deadlock.
            self.recoveryQueue.async { self.handleConfigurationChange(of: id) }
        }
        let stale = lock.withLock { () -> NSObjectProtocol? in
            guard engine === observed else { return observer }
            let previous = configurationObserver
            configurationObserver = observer
            return previous
        }
        if let stale { NotificationCenter.default.removeObserver(stale) }
    }

    private func handleConfigurationChange(of id: ObjectIdentifier) {
        restartLock.lock()
        defer { restartLock.unlock() }
        let (current, paused, chunkCb, eventCb) = lock.withLock {
            () -> (AVAudioEngine?, Bool, (@Sendable (Data) -> Void)?, (@Sendable (AudioCaptureEvent) -> Void)?) in
            return (engine, isPausedForInterruption, chunkHandler, eventHandler)
        }
        // A replaced engine, or one that still runs, needs nothing; an interrupted one is rebuilt
        // when the interruption ends.
        guard let current, ObjectIdentifier(current) == id, !current.isRunning, !paused, let chunkCb else {
            return
        }
        if restartEngineAfterSystemEvent(onChunkLe: chunkCb) {
            eventCb?(.routeChanged(micResumed: true))
        } else {
            eventCb?(.engineStopped(reason: "audio configuration change"))
        }
    }

    private func restartEngineAfterSystemEvent(onChunkLe: @escaping @Sendable (Data) -> Void) -> Bool {
        restartLock.lock()
        defer { restartLock.unlock() }
        let (oldEngine, generation) = lock.withLock { () -> (AVAudioEngine?, UInt64) in
            let prev = engine
            engine = nil
            return (prev, captureGeneration)
        }
        if let oldEngine {
            oldEngine.inputNode.removeTap(onBus: 0)
            oldEngine.stop()
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try configureAudioSession(session)
            let newEngine = try buildAndStartEngine(onChunkLe: onChunkLe)
            let stillActive = lock.withLock { () -> Bool in
                guard isCapturing, captureGeneration == generation else { return false }
                engine = newEngine
                return true
            }
            if !stillActive {
                newEngine.inputNode.removeTap(onBus: 0)
                newEngine.stop()
                return false
            }
            observeConfigurationChanges(of: newEngine)
            return true
        } catch {
            return false
        }
    }
}
#else
/// Non-iOS deterministic capture source for macOS SwiftPM builds and unit tests.
public final class HifzAudioCapture: AudioCaptureSource, @unchecked Sendable {
    private let lock = NSLock()
    private var activeChunkHandler: (@Sendable (Data) -> Void)?
    private var activeEventHandler: (@Sendable (AudioCaptureEvent) -> Void)?
    public var permissionGranted: Bool = true

    public init() {}

    public func hasPermission() -> Bool { permissionGranted }
    public func requestPermission() async -> Bool { permissionGranted }

    public func startCapture(
        onChunkLe: @escaping @Sendable (Data) -> Void,
        onEvent: @escaping @Sendable (AudioCaptureEvent) -> Void
    ) throws {
        guard permissionGranted else {
            throw HifzAudioCaptureError.permissionDenied
        }
        lock.withLock {
            activeChunkHandler = onChunkLe
            activeEventHandler = onEvent
        }
    }

    public func stopCapture() {
        lock.withLock {
            activeChunkHandler = nil
            activeEventHandler = nil
        }
    }

    /// Injects packed Little-Endian `Int16` PCM bytes during macOS unit tests.
    public func injectSyntheticPcmLe(_ pcmLe: Data) {
        let handler = lock.withLock { activeChunkHandler }
        handler?(pcmLe)
    }

    /// Injects synthetic 16 kHz PCM samples during macOS unit tests.
    public func injectSyntheticChunk(_ samples: [Int16]) {
        var data = Data(capacity: samples.count * MemoryLayout<Int16>.size)
        for sample in samples {
            var le = sample.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        injectSyntheticPcmLe(data)
    }

    /// Injects a simulated interruption / route-change event during unit tests.
    public func injectEvent(_ event: AudioCaptureEvent) {
        let handler = lock.withLock { activeEventHandler }
        handler?(event)
    }
}
#endif
