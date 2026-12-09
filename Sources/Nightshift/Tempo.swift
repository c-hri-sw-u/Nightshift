import Accelerate
import Foundation

/// Tempo and beat grid of a stretch of music. Runs off the audio thread, on a copy of the audio.
///
/// 1. Onset strength: the audio is brought down to about 11–12 kHz, cut into short overlapping frames
///    (~170 a second), and for each frame the rise in log-compressed spectrum over the last frame is summed
///    (spectral flux). Drum hits and note starts make peaks; held notes don't.
/// 2. Tempo: the autocorrelation of that envelope, read at the period of each tempo from 70 to 180 BPM (and at
///    two, three and four times that period), weighted towards tempos around 125, gives a first guess.
/// 3. Beat grid: around the guess, a comb of evenly spaced teeth is slid over the envelope; the spacing and
///    offset where the teeth catch the most onset are the exact tempo and where the beats fall.
enum Tempo {
    struct Estimate: Equatable {
        var bpm: Double
        /// Seconds from the start of the audio to one beat (the first one in it)
        var firstBeat: Double
        /// How clearly the beat stands out from the rest of the onsets; above `sure` the result can be trusted
        var strength: Double
        var confident: Bool { strength >= Tempo.sure }
    }

    static let sure = 2.5
    static let range = 70.0...180.0

    static func estimate(_ samples: [Float], sampleRate: Double) -> Estimate? {
        let decimate = max(1, Int((sampleRate / 11_025).rounded(.down)))
        let rate = sampleRate / Double(decimate)
        guard let (env, low) = onsets(samples, decimate: decimate) else { return nil }
        let frameRate = rate / Double(hop)
        guard Double(env.count) / frameRate >= 6 else { return nil }

        // 2. First guess from the autocorrelation
        let ac = autocorrelation(env, maxLag: Int(frameRate * 60 / range.lowerBound * 4) + 2)
        func acAt(_ lag: Double) -> Double {
            let i = Int(lag), t = lag - Double(i)
            guard i + 1 < ac.count else { return 0 }
            return ac[i] * (1 - t) + ac[i + 1] * t
        }
        var guess = 0.0, best = -Double.infinity
        var bpm = range.lowerBound
        while bpm < range.upperBound {
            let lag = frameRate * 60 / bpm
            let periodic = acAt(lag) + 0.5 * acAt(2 * lag) + 0.33 * acAt(3 * lag) + 0.25 * acAt(4 * lag)
            let prior = exp(-0.5 * pow(log2(bpm / 125) / 0.8, 2))
            let score = periodic * prior
            if score > best { best = score; guess = bpm }
            bpm += 0.25
        }
        guard guess > 0 else { return nil }

        // 3. Exact tempo and phase from a comb around the guess
        let mean = env.reduce(0, +) / Double(env.count)
        guard mean > 0 else { return nil }
        func sample(_ x: Double) -> Double {
            let i = Int(x), t = x - Double(i)
            guard i >= 0, i + 1 < env.count else { return 0 }
            return env[i] * (1 - t) + env[i + 1] * t
        }
        var bestBPM = guess, bestPhase = 0.0, bestScore = -Double.infinity
        var candidate = guess * 0.97
        while candidate <= guess * 1.03 {
            let period = frameRate * 60 / candidate
            let teeth = Int((Double(env.count) - 1) / period)
            guard teeth >= 4 else { candidate += 0.02; continue }
            var phase = 0.0
            while phase < period {
                var sum = 0.0
                for k in 0..<teeth { sum += sample(phase + Double(k) * period) }
                let score = sum / Double(teeth)
                if score > bestScore { bestScore = score; bestBPM = candidate; bestPhase = phase }
                phase += 0.25
            }
            candidate += 0.02
        }
        // The comb may have caught the off-beats (hi-hats are loud onsets): the beat is where the low end hits
        func lowComb(_ phase: Double) -> Double {
            let period = frameRate * 60 / bestBPM
            var sum = 0.0, k = 0.0
            while phase + k * period < Double(low.count - 1) {
                let x = phase + k * period, i = Int(x), t = x - Double(i)
                sum += low[i] * (1 - t) + low[i + 1] * t
                k += 1
            }
            return sum
        }
        let offbeat = bestPhase + frameRate * 60 / bestBPM / 2
        if lowComb(offbeat) > lowComb(bestPhase) * 1.1 { bestPhase = offbeat }
        // An onset shows in the frame whose window it has just come into; place the beat at that point
        let firstBeat = (bestPhase * Double(hop) + Double(fftSize) * 0.5) / rate - beatLatency
        return Estimate(bpm: (bestBPM * 100).rounded() / 100, firstBeat: max(0, firstBeat), strength: bestScore / mean)
    }

    // MARK: Onset strength

    private static let fftSize = 512
    private static let hop = 64
    /// Measured with click tracks: how far after the onset the flux of a frame peaks
    private static let beatLatency = -0.017

    /// Onset strength over the whole spectrum, and over the low end only (below ~150 Hz: kick drums)
    private static func onsets(_ samples: [Float], decimate: Int) -> ([Double], [Double])? {
        let n = fftSize, half = n / 2
        // Down to ~11 kHz by averaging (enough for where things start, and 4x less work)
        let count = samples.count / decimate
        guard count > n * 4 else { return nil }
        var mono = [Float](repeating: 0, count: count)
        samples.withUnsafeBufferPointer { src in
            for i in 0..<count {
                var s: Float = 0
                for j in 0..<decimate { s += src[i * decimate + j] }
                mono[i] = s / Float(decimate)
            }
        }
        let log2n = vDSP_Length(log2(Double(n)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }
        var window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))

        let frames = (count - n) / hop + 1
        var env = [Double](repeating: 0, count: frames)
        var lowEnv = [Double](repeating: 0, count: frames)
        let lowBins = 8
        var frame = [Float](repeating: 0, count: n)
        var real = [Float](repeating: 0, count: half), imag = [Float](repeating: 0, count: half)
        var mags = [Float](repeating: 0, count: half), previous = [Float](repeating: 0, count: half)
        var rise = [Float](repeating: 0, count: half)
        var one: Float = 1, compression: Float = 1000
        for f in 0..<frames {
            mono.withUnsafeBufferPointer { src in
                vDSP_vmul(src.baseAddress! + f * hop, 1, window, 1, &frame, 1, vDSP_Length(n))
            }
            real.withUnsafeMutableBufferPointer { re in
                imag.withUnsafeMutableBufferPointer { im in
                    var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                    frame.withUnsafeBufferPointer { fp in
                        fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    split.imagp[0] = 0   // Nyquist packed here; leave it out
                    vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(half))
                }
            }
            // log(1 + C·|X|): loud and quiet hits count alike
            vDSP_vsmul(mags, 1, &compression, &mags, 1, vDSP_Length(half))
            vDSP_vsadd(mags, 1, &one, &mags, 1, vDSP_Length(half))
            var c = Int32(half)
            vvlogf(&mags, mags, &c)
            vDSP_vsub(previous, 1, mags, 1, &rise, 1, vDSP_Length(half))   // mags − previous
            var zero: Float = 0
            vDSP_vthres(rise, 1, &zero, &rise, 1, vDSP_Length(half))        // Rises only
            var sum: Float = 0
            vDSP_sve(rise, 1, &sum, vDSP_Length(half))
            env[f] = f == 0 ? 0 : Double(sum)
            var lowSum: Float = 0
            vDSP_sve(rise, 1, &lowSum, vDSP_Length(lowBins))
            lowEnv[f] = f == 0 ? 0 : Double(lowSum)
            swap(&previous, &mags)
        }
        // Take away the slow swell (a moving average over ~0.4 s) and keep what stands above it
        let span = Int(0.2 * 11_025 / Double(hop))   // ~0.2 s either side
        func aboveSwell(_ x: [Double]) -> [Double] {
            var prefix = [Double](repeating: 0, count: frames + 1)
            for i in 0..<frames { prefix[i + 1] = prefix[i] + x[i] }
            var out = [Double](repeating: 0, count: frames)
            for i in 0..<frames {
                let lo = max(0, i - span), hi = min(frames, i + span + 1)
                out[i] = max(0, x[i] - (prefix[hi] - prefix[lo]) / Double(hi - lo))
            }
            return out
        }
        return (aboveSwell(env), aboveSwell(lowEnv))
    }

    private static func autocorrelation(_ x: [Double], maxLag: Int) -> [Double] {
        let n = x.count
        let lags = min(maxLag, n - 1)
        var ac = [Double](repeating: 0, count: max(0, lags + 1))
        x.withUnsafeBufferPointer { p in
            for lag in 0...lags {
                var s = 0.0
                vDSP_dotprD(p.baseAddress!, 1, p.baseAddress! + lag, 1, &s, vDSP_Length(n - lag))
                ac[lag] = s / Double(n - lag)
            }
        }
        return ac
    }
}
