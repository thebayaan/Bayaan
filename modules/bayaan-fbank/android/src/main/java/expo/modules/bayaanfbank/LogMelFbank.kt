// @ai-generated
package expo.modules.bayaanfbank

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/**
 * The follower's 80-bin log-mel features, as Tilawa's JS Fbank computes them
 * (node_modules/@tilawa/core-v1/dist/runtime/fbank.js): Kaldi fbank at 16 kHz
 * with a 25 ms povey window, 10 ms shift, snip_edges, per-frame DC removal,
 * pre-emphasis 0.97, a 512-point FFT, 80 mel bins from 20 Hz to
 * [highFrequency], no dither, the log floored at the float32 epsilon.
 *
 * Sums run in double, as the JS does, so the frames match it to float
 * rounding. Kept free of Android types so it runs in a plain JVM test.
 */
class LogMelFbank(highFrequency: Double) {
  private val starts = IntArray(MELS)
  private val weights: Array<DoubleArray>
  private val re = DoubleArray(NFFT)
  private val im = DoubleArray(NFFT)

  init {
    val lo = mel(20.0)
    val hi = mel(highFrequency)
    val step = (hi - lo) / (MELS + 1)
    weights = Array(MELS) { m ->
      val l = lo + m * step
      val c = lo + (m + 1) * step
      val r = lo + (m + 2) * step
      val bins = ArrayList<Double>()
      var first = -1
      for (k in 0 until NFFT / 2) {
        val f = mel(k * SAMPLE_RATE / NFFT)
        val v = min((f - l) / (c - l), (r - f) / (r - c))
        if (v > 0) {
          if (first < 0) first = k
          bins.add(v)
        }
      }
      starts[m] = max(first, 0)
      bins.toDoubleArray()
    }
  }

  /**
   * Writes every complete frame of [samples] (the first [count] of them) into
   * [out], 80 floats a frame, at most [maxFrames] and as many as [out] holds.
   * @return the frames written
   */
  fun compute(samples: FloatArray, count: Int, out: FloatArray, maxFrames: Int = out.size / MELS): Int {
    val available = if (count >= WIN) (count - WIN) / HOP + 1 else 0
    val frames = min(available, min(maxFrames, out.size / MELS))
    for (t in 0 until frames) {
      val off = t * HOP
      var mean = 0.0
      for (i in 0 until WIN) mean += samples[off + i]
      mean /= WIN
      var prev = samples[off] - mean
      for (i in 0 until WIN) {
        val x = samples[off + i] - mean
        re[i] = (x - 0.97 * prev) * POVEY[i]
        prev = x
      }
      re.fill(0.0, WIN, NFFT)
      im.fill(0.0)
      fft(re, im)
      val row = t * MELS
      for (m in 0 until MELS) {
        val w = weights[m]
        val start = starts[m]
        var e = 0.0
        for (j in w.indices) {
          val k = start + j
          e += w[j] * (re[k] * re[k] + im[k] * im[k])
        }
        out[row + m] = ln(max(e, EPS)).toFloat()
      }
    }
    return frames
  }

  companion object {
    const val SAMPLE_RATE = 16000.0
    const val WIN = 400
    const val HOP = 160
    const val NFFT = 512
    const val MELS = 80
    // The float32 epsilon, as the JS floors the log.
    const val EPS = 1.1920928955078125e-7

    private fun mel(hz: Double) = 1127.0 * ln(1.0 + hz / 700.0)

    private val POVEY = DoubleArray(WIN) { i ->
      (0.5 - 0.5 * cos(2.0 * PI * i / (WIN - 1))).pow(0.85)
    }
    private val COS = DoubleArray(NFFT / 2) { k -> cos(-2.0 * PI * k / NFFT) }
    private val SIN = DoubleArray(NFFT / 2) { k -> sin(-2.0 * PI * k / NFFT) }
    private val REVERSED = IntArray(NFFT) { i ->
      var r = 0
      var x = i
      var b = 1
      while (b < NFFT) {
        r = (r shl 1) or (x and 1)
        b = b shl 1
        x = x shr 1
      }
      r
    }

    /** In-place radix-2 FFT of size NFFT. */
    private fun fft(re: DoubleArray, im: DoubleArray) {
      for (i in 0 until NFFT) {
        val j = REVERSED[i]
        if (i < j) {
          val r = re[i]; re[i] = re[j]; re[j] = r
          val m = im[i]; im[i] = im[j]; im[j] = m
        }
      }
      var len = 2
      while (len <= NFFT) {
        val half = len shr 1
        val stride = NFFT / len
        var a = 0
        while (a < NFFT) {
          for (k in 0 until half) {
            val wr = COS[k * stride]
            val wi = SIN[k * stride]
            val p = a + k
            val q = p + half
            val xr = re[q] * wr - im[q] * wi
            val xi = re[q] * wi + im[q] * wr
            re[q] = re[p] - xr
            im[q] = im[p] - xi
            re[p] += xr
            im[p] += xi
          }
          a += len
        }
        len = len shl 1
      }
    }
  }
}
