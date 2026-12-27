import Foundation

/// Holds the beat back until you hear it. Halation hears Spotify before the speakers do, and Bluetooth can be a fifth of a second behind.
struct SoundDelay {
    /// Working out the beat and showing it already takes about this long.
    static let alreadyLate = 0.02
    private var past: [(time: TimeInterval, frame: SoundFrame)] = []

    /// Gives back the sound as it was `delay` seconds ago.
    mutating func step(_ frame: SoundFrame, at time: TimeInterval, delay: TimeInterval) -> SoundFrame {
        let wait = min(0.5, delay - Self.alreadyLate)
        guard wait > 0 else { past = []; return frame }
        // After a gap, such as a hidden window, the old sound means nothing.
        if let last = past.last, time - last.time > 0.25 || time < last.time { past = [] }
        if past.last?.time != time { past.append((time, frame)) }
        // The newest one that's old enough. Everything before it is finished with.
        while past.count > 1, past[1].time <= time - wait { past.removeFirst() }
        return past[0].time <= time - wait ? past[0].frame : SoundFrame(beats: past[0].frame.beats)
    }
}
