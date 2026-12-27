import Accelerate

/// Turns sound into 24 levels and a beat, about 94 times a second. Keeps only the last 2,048 samples, in memory.
final class SoundAnalyzer {
    private(set) var frame = SoundFrame()
    private(set) var time = 0.0                    // seconds of sound heard
    private(set) var beats = 0, strongBeats: [Double] = [], beatTimes: [Double] = []
    private let rate: Double, hop = 512
    private var beatFinder = BeatFinder()
    private var history = [Float](repeating: 0, count: 2048), pending: [Float] = [], heard = 0
    private let longWindow = vDSP.window(ofType: Float.self, usingSequence: .hanningNormalized, count: 2048, isHalfWindow: false)
    private let shortWindow = vDSP.window(ofType: Float.self, usingSequence: .hanningNormalized, count: 1024, isHalfWindow: false)
    private let longFFT = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let shortFFT = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let edges: [Int]
    private var peaks = [Float](repeating: -60, count: 24)
    // Outputs above 64 kHz are brought down to about 48 kHz, so every speaker behaves the same.
    private let skip: Int, filter: [Float]
    private var tail: [Float] = []

    init(rate outputRate: Double) {
        let skip = outputRate > 64000 ? max(2, Int((outputRate / 48000).rounded())) : 1
        self.skip = skip
        rate = outputRate / Double(skip)
        filter = skip == 1 ? [] : Self.lowPass(skip)
        // 24 bands from 40 Hz to 14 kHz, evenly spaced by ear. Each is at least one step wide.
        let step = rate / 2048
        var edges = [max(1, Int((40 / step).rounded()))]
        for i in 1...24 { edges.append(max(edges[i - 1] + 1, Int((40 * pow(350, Double(i) / 24) / step).rounded()))) }
        self.edges = edges.map { min($0, 1023) }
    }

    /// Takes mono samples in any amount.
    func feed(_ samples: [Float]) {
        pending += skip == 1 ? samples : slowed(samples)
        while pending.count >= hop {
            history.removeFirst(hop)
            history += pending[0..<hop]
            pending.removeFirst(hop)
            heard += hop
            step()
        }
    }

    private func step() {
        time = Double(heard) / rate
        let passed = Float(Double(hop) / rate), recent = Array(history[1024...])
        frame.loudness = 10 * log10(vDSP.meanSquare(recent) + 1e-12)

        // Each band is measured against its own loudest moment of the last 8 seconds or so.
        let power = Self.power(history, longWindow, longFFT)
        for b in 0..<24 {
            let low = edges[b], high = max(low + 1, edges[b + 1])
            let level = 10 * log10(vDSP.mean(power[low..<high]) + 1e-13)
            peaks[b] = max(level, peaks[b] - passed * 3, -88)
            let target = frame.loudness < -75 ? 0 : max(0, min(1, (level - peaks[b] + 26) / 26))
            frame.bands[b] += (target - frame.bands[b]) * (1 - exp(-passed / (target > frame.bands[b] ? 0.010 : 0.180)))
        }

        let short = Self.power(recent, shortWindow, shortFFT)
        let beat = beatFinder.step(bands: BeatFinder.bins.map { 10 * log10(vDSP.mean(short[$0]) + 1e-11) }, loudness: frame.loudness, time: time)
        switch beat {
        case .strong: frame.beat = 1
        case .soft: frame.beat = max(frame.beat, 0.35)
        case .none: frame.beat *= exp(-passed / 0.155); return
        }
        beats += 1
        frame.beats = beats
        beatTimes = beatTimes.suffix(200) + [time]
        if beat == .strong { strongBeats = strongBeats.suffix(200) + [time] }
    }

    private static func power(_ samples: [Float], _ window: [Float], _ fft: vDSP.FFT<DSPSplitComplex>) -> [Float] {
        let count = samples.count, half = count / 2, shaped = vDSP.multiply(samples, window)
        var real = [Float](repeating: 0, count: half), imaginary = real, result = real
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                shaped.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                fft.forward(input: split, output: &split)
                split.imagp[0] = 0
                vDSP_zvmags(&split, 1, &result, 1, vDSP_Length(half))
            }
        }
        return vDSP.multiply(1 / Float(count * count), result)
    }

    private static func lowPass(_ skip: Int) -> [Float] {
        let count = 32 * skip + 1, middle = Double(count - 1) / 2, cutoff = 0.45 / Double(skip)
        let shape = (0..<count).map { n -> Float in
            let x = Double(n) - middle, wave = x == 0 ? 2 * cutoff : sin(2 * .pi * cutoff * x) / (.pi * x)
            return Float(wave * (0.54 - 0.46 * cos(2 * .pi * Double(n) / Double(count - 1))))
        }
        return vDSP.divide(shape, vDSP.sum(shape))
    }

    private func slowed(_ samples: [Float]) -> [Float] {
        tail += samples
        let count = tail.count < filter.count ? 0 : (tail.count - filter.count) / skip + 1
        guard count > 0 else { return [] }
        var result = [Float](repeating: 0, count: count)
        vDSP_desamp(tail, vDSP_Stride(skip), filter, &result, vDSP_Length(count), vDSP_Length(filter.count))
        tail.removeFirst(count * skip)
        return result
    }
}
