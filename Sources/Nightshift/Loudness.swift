import Foundation

/// How loud audio sounds, roughly: the RMS after a weighting that counts the deep low end less (a high-pass at
/// 120 Hz, below which laptop speakers and the ear give little) and the presence range a little more (a +4 dB
/// shelf from 1.5 kHz, as in ITU-R BS.1770). Used to set the warm-up beat against the song: a kick drum has most of
/// its energy down low, so by plain RMS it measures far louder than it sounds.
enum Loudness {
    static func rms(_ x: [Float], sampleRate: Double) -> Float {
        guard !x.isEmpty else { return 0 }
        var highPass = Section.highPass(120, sampleRate: sampleRate)
        var shelf = Section.highShelf(1500, gainDB: 4, sampleRate: sampleRate)
        var sum = 0.0
        for v in x {
            let y = shelf.process(highPass.process(Double(v)))
            sum += y * y
        }
        return Float((sum / Double(x.count)).squareRoot())
    }

    /// One biquad section (RBJ cookbook), direct form I
    struct Section {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        static func highPass(_ f: Double, sampleRate: Double) -> Section {
            let w = 2 * Double.pi * f / sampleRate, alpha = sin(w) / (2 * 0.7071), c = cos(w)
            let a0 = 1 + alpha
            return Section(b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0, a1: -2 * c / a0, a2: (1 - alpha) / a0)
        }

        static func highShelf(_ f: Double, gainDB: Double, sampleRate: Double) -> Section {
            let A = pow(10, gainDB / 40), w = 2 * Double.pi * f / sampleRate, c = cos(w)
            let alpha = sin(w) / 2 * (2.0).squareRoot(), s = 2 * A.squareRoot() * alpha
            let a0 = (A + 1) - (A - 1) * c + s
            return Section(b0: A * ((A + 1) + (A - 1) * c + s) / a0,
                           b1: -2 * A * ((A - 1) + (A + 1) * c) / a0,
                           b2: A * ((A + 1) + (A - 1) * c - s) / a0,
                           a1: 2 * ((A - 1) - (A + 1) * c) / a0,
                           a2: ((A + 1) - (A - 1) * c - s) / a0)
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }
}
