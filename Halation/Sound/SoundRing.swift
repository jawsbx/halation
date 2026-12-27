import Synchronization

/// A fixed-size buffer with no locks. The sound callback writes, the analysis queue reads. Nothing is saved.
final class SoundRing: @unchecked Sendable {
    static let size = 1 << 16
    let samples: UnsafeMutablePointer<Float>
    let written = Atomic<Int>(0), calls = Atomic<Int>(0), callsWithSound = Atomic<Int>(0)
    private var read = 0

    init() {
        samples = .allocate(capacity: Self.size)
        samples.initialize(repeating: 0, count: Self.size)
    }
    deinit { samples.deallocate() }

    /// Runs on the sound thread: copy only. No waiting, no memory requests.
    @inline(__always) func write(_ input: UnsafePointer<Float>, frames: Int, channels: Int) {
        var place = written.load(ordering: .relaxed), hasSound = false
        for i in 0..<frames {
            var mix: Float = 0
            for c in 0..<channels { mix += input[i * channels + c] }
            if mix != 0 { hasSound = true }
            samples[place & (Self.size - 1)] = mix / Float(channels)
            place += 1
        }
        written.store(place, ordering: .releasing)
        calls.add(1, ordering: .relaxed)
        if hasSound { callsWithSound.add(1, ordering: .relaxed) }
    }

    /// Everything new since last time. If the reader fell far behind, it skips to the present.
    func take() -> [Float] {
        let end = written.load(ordering: .acquiring)
        if end - read > Self.size / 2 { read = end - 4096 }
        defer { read = end }
        return (read..<end).map { samples[$0 & (Self.size - 1)] }
    }
}
