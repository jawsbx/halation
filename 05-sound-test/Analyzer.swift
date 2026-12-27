import Accelerate
import Foundation

/// Turns sound into 24 levels and a beat. No audio is kept: only the last 2,048 samples, in memory.
final class Analyzer {
    struct Frame { var bands = [Float](repeating: 0, count: 24); var beat: Float = 0; var loudness: Float = -120; var strong = false; var time = 0.0; var raw: [Float] = [] }
    let rate: Double, hop = 512, size = 2048
    private(set) var frame = Frame()
    private(set) var beats: [Double] = []          // times, in seconds of sound heard
    private var window = [Float](repeating: 0, count: 2048), history = [Float](repeating: 0, count: 2048), pending: [Float] = []
    private let big: vDSP.FFT<DSPSplitComplex>, small: vDSP.FFT<DSPSplitComplex>
    private var edges: [Int] = [], peak = [Float](repeating: -60, count: 24), recentE: [[Float]] = [], smallWindow = [Float](repeating: 0, count: 1024)
    private var flux: [Float] = [], heard = 0, lastBeat = -9.0, lastStrong = -9.0
    private let skip: Int; private var filter: [Float] = [], tail: [Float] = []   // for outputs above 64 kHz

    init(rate deviceRate: Double) {
        // fast outputs (88.2, 96, 192 kHz) are brought down to about 48 kHz, so every speaker behaves the same
        skip = deviceRate > 64000 ? max(2, Int((deviceRate / 48000).rounded())) : 1
        rate = deviceRate / Double(skip)
        if skip > 1 { let n = 32 * skip + 1, m = Double(n - 1) / 2, fc = 0.45 / Double(skip)
            filter = (0..<n).map { let x = Double($0) - m, s = x == 0 ? 2 * fc : sin(2 * .pi * fc * x) / (.pi * x); return Float(s * (0.54 - 0.46 * cos(2 * .pi * Double($0) / Double(n - 1)))) }
            filter = vDSP.divide(filter, vDSP.sum(filter)) }
        big = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)!
        small = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
        vDSP_hann_window(&window, 2048, Int32(vDSP_HANN_NORM)); vDSP_hann_window(&smallWindow, 1024, Int32(vDSP_HANN_NORM))
        // 24 bands from 40 Hz to 14 kHz, evenly spaced by ear. each is at least one bin wide
        let step = rate / 2048; var e = [max(1, Int((40 / step).rounded()))]
        for i in 1...24 { let f = 40 * pow(14000 / 40, Double(i) / 24); e.append(max(e[i - 1] + 1, Int((f / step).rounded()))) }
        edges = e.map { min($0, 1023) }
    }

    private func power(_ x: [Float], _ w: [Float], _ fft: vDSP.FFT<DSPSplitComplex>) -> [Float] {
        let n = x.count, h = n / 2; let y = vDSP.multiply(x, w); var re = [Float](repeating: 0, count: h), im = re, out = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            y.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(h)) }
            fft.forward(input: s, output: &s); s.imagp[0] = 0
            vDSP_zvmags(&s, 1, &out, 1, vDSP_Length(h)) } }
        return vDSP.multiply(1 / Float(n * n), out)
    }

    /// Give it mono samples in any amount. Calls `each` for every new frame (about 94 a second at 48 kHz).
    func feed(_ x: [Float], each: ((Frame) -> Void)? = nil) {
        pending += skip == 1 ? x : slower(x)
        while pending.count >= hop {
            history.removeFirst(hop); history += pending[0..<hop]; pending.removeFirst(hop); heard += hop; step(); each?(frame)
        }
    }

    private func slower(_ x: [Float]) -> [Float] {
        tail += x; let n = tail.count < filter.count ? 0 : (tail.count - filter.count) / skip + 1; guard n > 0 else { return [] }
        var out = [Float](repeating: 0, count: n); vDSP_desamp(tail, vDSP_Stride(skip), filter, &out, vDSP_Length(n), vDSP_Length(filter.count)); tail.removeFirst(n * skip); return out
    }

    private func step() {
        let now = Double(heard) / rate, dt = Float(Double(hop) / rate)
        let recent = Array(history[1024...]); let loud = 10 * log10(vDSP.meanSquare(recent) + 1e-12); frame.loudness = loud; frame.time = now; frame.strong = false
        // levels: each band is measured against its own loudest moment of the last 8 seconds or so
        let p = power(history, window, big)
        for b in 0..<24 {
            let lo = edges[b], hi = max(lo + 1, edges[b + 1]); let db = 10 * log10(vDSP.mean(p[lo..<hi]) + 1e-13)
            peak[b] = max(db, peak[b] - dt * 3, -88); let target = loud < -75 ? 0 : max(0, min(1, (db - peak[b] + 26) / 26))
            let k = 1 - exp(-dt / (target > frame.bands[b] ? 0.010 : 0.180)); frame.bands[b] += (target - frame.bands[b]) * k
        }
        // beats: a sudden rise in the low end, with a little help from the rest
        let q = power(recent, smallWindow, small)
        let e = [1..<2, 2..<3, 3..<5, 5..<9, 38..<107].map { 10 * log10(vDSP.mean(q[$0]) + 1e-11) }   // about 47 Hz a step, no overlaps
        var f: Float = 0; if recentE.count == 5 { for (i, w) in [Float(1), 1, 0.8, 0.5, 0.35].enumerated() { let near = max(0, min(1, (e[i] - (loud - 42)) / 20)); f += w * near * max(0, min(24, e[i] - recentE.map { $0[i] }.max()!)) } }
        frame.raw = e; recentE.append(e); if recentE.count > 5 { recentE.removeFirst() }   // the last 50 ms: a dip and recovery isn't a beat
        let mean = flux.isEmpty ? 0 : vDSP.mean(flux), sd = flux.isEmpty ? 0 : sqrt(vDSP.meanSquare(flux.map { $0 - mean }))
        if loud > -70, flux.count > 40, f > max(7, mean + 1.7 * sd), now - lastBeat > 0.18 {
            lastBeat = now; beats.append(now); if beats.count > 600 { beats.removeFirst(100) }
            if now - lastStrong >= 1.0 / 3 { lastStrong = now; frame.beat = 1; frame.strong = true } else { frame.beat = max(frame.beat, 0.35) }
        } else { frame.beat *= exp(-dt / 0.155) }
        flux.append(f); if flux.count > 140 { flux.removeFirst() }
    }

    /// The steady tempo, if there is one, and how many of the last beats sit on it.
    func tempo() -> (bpm: Double, steady: Double)? {
        let b = beats.filter { $0 > frame.time - 16 }; guard b.count >= 10 else { return nil }
        var best = (0.0, 0.0)
        for i in 0...260 { let bpm = 70 + Double(i) * 0.5, T = 60 / bpm; var c = 0.0, s = 0.0; for t in b { c += cos(2 * .pi * t / T); s += sin(2 * .pi * t / T) }
            let r = hypot(c, s) / Double(b.count) * (1 - 0.08 * abs(log2(bpm / 118))); if r > best.1 { best = (bpm, r) } }
        let T = 60 / best.0; var c = 0.0, s = 0.0; for t in b { c += cos(2 * .pi * t / T); s += sin(2 * .pi * t / T) }; let ph = atan2(s, c) / (2 * .pi)
        let on = b.filter { let x = ($0 / T - ph); return abs(x - x.rounded()) * T < 0.045 }.count
        return (best.0, Double(on) / Double(b.count))
    }
}
