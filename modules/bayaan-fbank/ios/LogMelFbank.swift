// @ai-generated
import Foundation

/// The follower's 80-bin log-mel features, as Tilawa's JS Fbank computes them
/// (node_modules/@tilawa/core-v1/dist/runtime/fbank.js): Kaldi fbank at 16 kHz
/// with a 25 ms povey window, 10 ms shift, snip_edges, per-frame DC removal,
/// pre-emphasis 0.97, a 512-point FFT, 80 mel bins from 20 Hz to
/// `highFrequency`, no dither, the log floored at the float32 epsilon.
///
/// Sums run in Double, as the JS does, so the frames match it to float
/// rounding. A line-for-line twin of android/.../LogMelFbank.kt.
final class LogMelFbank {
  static let sampleRate = 16000.0
  static let win = 400
  static let hop = 160
  static let nfft = 512
  static let mels = 80
  // The float32 epsilon, as the JS floors the log.
  static let eps = 1.1920928955078125e-7

  private static func mel(_ hz: Double) -> Double { 1127.0 * log(1.0 + hz / 700.0) }

  private static let povey: [Double] = (0..<win).map { i in
    pow(0.5 - 0.5 * cos(2.0 * Double.pi * Double(i) / Double(win - 1)), 0.85)
  }
  private static let cosTable: [Double] = (0..<(nfft / 2)).map { k in
    cos(-2.0 * Double.pi * Double(k) / Double(nfft))
  }
  private static let sinTable: [Double] = (0..<(nfft / 2)).map { k in
    sin(-2.0 * Double.pi * Double(k) / Double(nfft))
  }
  private static let reversed: [Int] = (0..<nfft).map { i in
    var r = 0
    var x = i
    var b = 1
    while b < nfft {
      r = (r << 1) | (x & 1)
      b <<= 1
      x >>= 1
    }
    return r
  }

  private var starts = [Int](repeating: 0, count: mels)
  private var weights: [[Double]] = []
  private var re = [Double](repeating: 0, count: nfft)
  private var im = [Double](repeating: 0, count: nfft)

  init(highFrequency: Double) {
    let lo = LogMelFbank.mel(20.0)
    let hi = LogMelFbank.mel(highFrequency)
    let step = (hi - lo) / Double(LogMelFbank.mels + 1)
    for m in 0..<LogMelFbank.mels {
      let l = lo + Double(m) * step
      let c = lo + Double(m + 1) * step
      let r = lo + Double(m + 2) * step
      var bins: [Double] = []
      var first = -1
      for k in 0..<(LogMelFbank.nfft / 2) {
        let f = LogMelFbank.mel(Double(k) * LogMelFbank.sampleRate / Double(LogMelFbank.nfft))
        let v = min((f - l) / (c - l), (r - f) / (r - c))
        if v > 0 {
          if first < 0 { first = k }
          bins.append(v)
        }
      }
      starts[m] = max(first, 0)
      weights.append(bins)
    }
  }

  /// Writes every complete frame of the first `count` samples into `out`,
  /// 80 floats a frame, at most `maxFrames`.
  /// - Returns: the frames written
  func compute(
    samples: UnsafePointer<Float>, count: Int,
    out: UnsafeMutablePointer<Float>, maxFrames: Int
  ) -> Int {
    let win = LogMelFbank.win
    let nfft = LogMelFbank.nfft
    let mels = LogMelFbank.mels
    let available = count >= win ? (count - win) / LogMelFbank.hop + 1 : 0
    let frames = min(available, maxFrames)
    if frames <= 0 { return 0 }
    re.withUnsafeMutableBufferPointer { re in
      im.withUnsafeMutableBufferPointer { im in
        for t in 0..<frames {
          let off = t * LogMelFbank.hop
          var mean = 0.0
          for i in 0..<win { mean += Double(samples[off + i]) }
          mean /= Double(win)
          var prev = Double(samples[off]) - mean
          for i in 0..<win {
            let x = Double(samples[off + i]) - mean
            re[i] = (x - 0.97 * prev) * LogMelFbank.povey[i]
            prev = x
          }
          for i in win..<nfft { re[i] = 0 }
          for i in 0..<nfft { im[i] = 0 }
          LogMelFbank.fft(re, im)
          let row = t * mels
          for m in 0..<mels {
            let w = weights[m]
            let start = starts[m]
            var e = 0.0
            for j in 0..<w.count {
              let k = start + j
              e += w[j] * (re[k] * re[k] + im[k] * im[k])
            }
            out[row + m] = Float(log(max(e, LogMelFbank.eps)))
          }
        }
      }
    }
    return frames
  }

  /// In-place radix-2 FFT of size nfft.
  private static func fft(
    _ re: UnsafeMutableBufferPointer<Double>, _ im: UnsafeMutableBufferPointer<Double>
  ) {
    for i in 0..<nfft {
      let j = reversed[i]
      if i < j {
        re.swapAt(i, j)
        im.swapAt(i, j)
      }
    }
    var len = 2
    while len <= nfft {
      let half = len >> 1
      let stride = nfft / len
      var a = 0
      while a < nfft {
        for k in 0..<half {
          let wr = cosTable[k * stride]
          let wi = sinTable[k * stride]
          let p = a + k
          let q = p + half
          let xr = re[q] * wr - im[q] * wi
          let xi = re[q] * wi + im[q] * wr
          re[q] = re[p] - xr
          im[q] = im[p] - xi
          re[p] += xr
          im[p] += xi
        }
        a += len
      }
      len <<= 1
    }
  }
}
