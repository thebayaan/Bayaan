// @ai-generated
package expo.modules.bayaanfbank

import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import expo.modules.kotlin.typedarray.Float32Array
import java.nio.ByteOrder

/**
 * Log-mel features for the recitation follower, off the JS interpreter.
 * Synchronous: a 480 ms chunk is about 48 frames, well under a millisecond
 * here, where the JS took tens of milliseconds.
 */
class BayaanFbankModule : Module() {
  // One fbank (and its scratch buffers) per upper frequency. JS calls in on
  // its one thread, so the lock only guards against a second runtime.
  private val banks = HashMap<Double, LogMelFbank>()
  private var input = FloatArray(0)
  private var output = FloatArray(0)

  override fun definition() = ModuleDefinition {
    Name("BayaanFbank")

    Function("computeFrames") { samples: Float32Array, count: Int, out: Float32Array, highFrequency: Double ->
      synchronized(this@BayaanFbankModule) {
        val n = count.coerceIn(0, samples.length)
        if (input.size < n) input = FloatArray(n)
        if (output.size < out.length) output = FloatArray(out.length)
        samples.toDirectBuffer().order(ByteOrder.nativeOrder()).asFloatBuffer().get(input, 0, n)
        val bank = banks.getOrPut(highFrequency) { LogMelFbank(highFrequency) }
        val frames = bank.compute(input, n, output, out.length / LogMelFbank.MELS)
        out.toDirectBuffer().order(ByteOrder.nativeOrder()).asFloatBuffer()
          .put(output, 0, frames * LogMelFbank.MELS)
        frames
      }
    }
  }
}
