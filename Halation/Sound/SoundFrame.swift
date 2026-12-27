import Foundation

/// What the light and collage react to. Only ever numbers, never sound.
struct SoundFrame: Equatable, Sendable {
    var bands = [Float](repeating: 0, count: 24)   // 0 to 1, bass first
    var beat: Float = 0                            // jumps to 1 on a beat, then fades
    var beats = 0                                  // how many beats so far
    var loudness: Float = -120                     // decibels
}

enum SoundState: Equatable, Sendable {
    case off            // Spotify is paused or closed, so nothing is listening
    case starting       // may be waiting for you to answer macOS
    case hearing
    case silent         // Spotify is playing but no sound arrives. Usually a refused permission
    case failed
}

extension SoundFrame {
    /// Made-up music at 92 beats a minute, for trying the app without Spotify.
    static func pretend(_ time: TimeInterval) -> SoundFrame {
        func pulse(_ t: Double) -> Double { exp(-4.2 * (t * 92 / 60).truncatingRemainder(dividingBy: 1)) }
        let kick = pulse(time), hat = pulse(time * 2 + 0.35)
        var frame = SoundFrame()
        frame.bands = (0..<24).map { band in
            let i = Double(band), low = exp(-pow((i - 3) / 4.2, 2)), middle = exp(-pow((i - 11) / 4.5, 2)), high = exp(-pow((i - 19) / 3.6, 2))
            let voice = 0.5 + 0.5 * sin(i * 2.4 + time * 3.1) * cos(i * 1.1 - time * 1.7)
            return Float(max(0, min(1, low * kick + middle * (0.25 + 0.6 * voice) + high * hat * (0.35 + 0.5 * voice))))
        }
        frame.beat = Float(kick); frame.beats = Int(time * 92 / 60); frame.loudness = -14
        return frame
    }
}
