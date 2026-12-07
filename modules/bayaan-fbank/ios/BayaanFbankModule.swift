// @ai-generated
import ExpoModulesCore

/// Log-mel features for the recitation follower, off the JS interpreter.
/// Synchronous: a 480 ms chunk is about 48 frames, well under a millisecond
/// here, where the JS took tens of milliseconds.
public class BayaanFbankModule: Module {
  // One fbank (and its scratch buffers) per upper frequency. JS calls in on
  // its one thread; the lock only guards against a second runtime.
  private var banks: [Double: LogMelFbank] = [:]
  private let lock = NSLock()

  public func definition() -> ModuleDefinition {
    Name("BayaanFbank")

    Function("computeFrames") {
      (samples: Float32Array, count: Int, out: Float32Array, highFrequency: Double) -> Int in
      self.lock.lock()
      defer { self.lock.unlock() }
      let n = max(0, min(count, samples.length))
      let maxFrames = out.length / LogMelFbank.mels
      let bank: LogMelFbank
      if let cached = self.banks[highFrequency] {
        bank = cached
      } else {
        bank = LogMelFbank(highFrequency: highFrequency)
        self.banks[highFrequency] = bank
      }
      let input = UnsafePointer(samples.rawPointer.assumingMemoryBound(to: Float.self))
      let output = out.rawPointer.assumingMemoryBound(to: Float.self)
      return bank.compute(samples: input, count: n, out: output, maxFrames: maxFrames)
    }
  }
}
