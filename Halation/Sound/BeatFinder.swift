import Accelerate

/// Finds beats from sudden rises in the low end, with a little help from the rest.
struct BeatFinder {
    static let bandCount = 5
    /// Where the five bands sit in a 1,024-sample analysis. About 47 Hz a step, with no overlaps.
    static let bins = [1..<2, 2..<3, 3..<5, 5..<9, 38..<107]
    private static let weights: [Float] = [1, 1, 0.8, 0.5, 0.35]

    enum Beat { case none, soft, strong }
    private var recent: [[Float]] = [], rises: [Float] = []
    private var lastBeat = -9.0, lastStrong = -9.0

    /// `bands` and `loudness` are in decibels, `time` in seconds of sound heard.
    mutating func step(bands: [Float], loudness: Float, time: Double) -> Beat {
        var rise: Float = 0
        if recent.count == 5 {
            for i in 0..<Self.bandCount {
                // Compare with the loudest moment of the last 50 ms. A dip and recovery isn't a beat.
                let before = recent.map { $0[i] }.max()!
                let presence = max(0, min(1, (bands[i] - (loudness - 42)) / 20))
                rise += Self.weights[i] * presence * max(0, min(24, bands[i] - before))
            }
        }
        recent.append(bands); if recent.count > 5 { recent.removeFirst() }
        defer { rises.append(rise); if rises.count > 140 { rises.removeFirst() } }

        guard loudness > -70, rises.count > 40, time - lastBeat > 0.18 else { return .none }
        let mean = vDSP.mean(rises), spread = sqrt(max(0, vDSP.meanSquare(rises) - mean * mean))
        guard rise > max(7, mean + 1.7 * spread) else { return .none }
        lastBeat = time
        // Never more than three strong pulses a second, for people sensitive to flashing.
        guard time - lastStrong >= 1.0 / 3 else { return .soft }
        lastStrong = time
        return .strong
    }
}
