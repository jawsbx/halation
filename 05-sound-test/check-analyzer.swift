import Foundation
// Checks the beat finder and levels on sound made by this file. No music, no permission needed.
@main struct Check {
    static var fails = 0
    static func say(_ ok: Bool, _ s: String) { print(ok ? "pass" : "FAIL", s); if !ok { fails += 1 } }
    static func run(_ x: [Float], _ r: Double) -> (Analyzer, [Analyzer.Frame]) { let a = Analyzer(rate: r); var F: [Analyzer.Frame] = []; var i = 0; while i < x.count { let n = min(480, x.count - i); a.feed(Array(x[i..<i + n])) { F.append($0) }; i += n }; return (a, F) }
    static func song(_ bpm: Double, _ r: Double, _ sec: Double, gain: Float = 0.5, bass: Float = 0.25, soft: Bool = false) -> ([Float], [Double]) {
        var g = SystemRandomNumberGenerator(); let T = 60 / bpm; var truth: [Double] = []; var t = 0.0; while t < sec { truth.append(t); t += T }
        var x = [Float](repeating: 0, count: Int(sec * r))
        for i in 0..<x.count { let s = Double(i) / r, p = s.truncatingRemainder(dividingBy: T), h = s.truncatingRemainder(dividingBy: T / 2)
            let kick = sin(2 * .pi * (52 * p + 5 * (1 - exp(-p * 38)))) * exp(-p * (soft ? 9 : 13)) * (soft ? min(1, p / 0.012) : 1)
            let low = sin(2 * .pi * 82 * s) * 0.6 + sin(2 * .pi * 164 * s) * 0.3, pad = sin(2 * .pi * 330 * s) * 0.12 + sin(2 * .pi * 495 * s) * 0.1
            let hat = Double.random(in: -1...1, using: &g) * exp(-h * 70) * 0.16
            x[i] = gain * (Float(kick) * 0.9 + bass * Float(low) + 0.5 * Float(pad) + Float(hat)) }
        return (x, truth) }
    static func score(_ found: [Double], _ truth: [Double]) -> (hit: Double, extra: Double, late: Double) {
        let t = truth.filter { $0 > 2 }, f = found.filter { $0 > 1.9 }; var late: [Double] = []; for x in t { if let m = f.filter({ $0 - x > -0.02 && $0 - x < 0.08 }).first { late.append(m - x) } }
        return (Double(late.count) / Double(max(1, t.count)), Double(f.count - late.count) / Double(max(1, t.count)), late.isEmpty ? 9 : late.sorted()[late.count / 2]) }
    static func main() {
        for (b, r) in [(72.0, 48000.0), (92, 44100), (120, 48000), (128, 96000), (174, 48000)] { let (x, t) = song(b, r, 24), (a, F) = run(x, r), s = score(a.beats, t); let bpm = a.tempo()?.bpm ?? 0
            let ratio = bpm / b; say(s.hit > 0.95 && s.extra < 0.08 && s.late < 0.04, String(format: "%.0f bpm at %.0f Hz: found %.0f%%, extra %.0f%%, %.0f ms after the hit, reads as %.1f bpm", b, r, s.hit * 100, s.extra * 100, s.late * 1000, bpm)); say([0.5, 1, 2].contains { abs(ratio - $0) < 0.02 }, "  tempo matches")
            let st = F.filter { $0.strong }.map { $0.time }; let gap = zip(st.dropFirst(), st).map { $0 - $1 }.min() ?? 1; say(gap > 0.333, String(format: "  strong pulses never closer than %.0f ms", gap * 1000)) }
        do { let (x, t) = song(100, 48000, 24, soft: true), (a, _) = run(x, 48000), s = score(a.beats, t); say(s.hit > 0.85, String(format: "soft drum: found %.0f%%, extra %.0f%%", s.hit * 100, s.extra * 100)) }
        do { let (x, _) = song(96, 48000, 20, gain: 0.005), (a, F) = run(x, 48000); let m = F.suffix(600).map { $0.bands.max()! }.max()!; say(m > 0.7 && a.beats.count > 20, String(format: "very quiet song still moves: top level %.2f, %d beats", m, a.beats.count)) }
        do { let (a, F) = run([Float](repeating: 0, count: 48000 * 6), 48000); say(a.beats.isEmpty && F.allSatisfy { $0.bands.max()! == 0 }, "silence: no beats, no movement") }
        do { let x = (0..<48000 * 14).map { i -> Float in let s = Double(i) / 48000; return Float(0.2 * (sin(2 * .pi * 110 * s) + sin(2 * .pi * 220.7 * s) + sin(2 * .pi * 331 * s)) * min(1, s / 2) * (0.85 + 0.15 * sin(2 * .pi * 0.3 * s))) }; let (a, _) = run(x, 48000); say(a.beats.filter { $0 > 3 }.count <= 2, "held chord with no drums: \(a.beats.filter { $0 > 3 }.count) false beats") }
        for (f, want) in [(50.0, 0...2), (440, 8...11), (3000, 16...19), (12000, 22...23)] { let (_, F) = run((0..<48000 * 3).map { Float(0.3 * sin(2 * .pi * f * Double($0) / 48000)) }, 48000); let b = F.last!.bands, top = b.indices.max { b[$0] < b[$1] }!; say(want.contains(top) || b[want].max()! > 0.95, "\(Int(f)) Hz tone lands in band \(top)") }
        do { let (x, _) = song(120, 48000, 20); let a = Analyzer(rate: 48000); let t = Date(); a.feed(x); let ms = Date().timeIntervalSince(t) * 1000 / (20 * 48000 / 512); say(ms < 1, String(format: "each analysis takes %.3f ms", ms)) }
        print(fails == 0 ? "all passed" : "\(fails) failed"); exit(fails == 0 ? 0 : 1) }
}
