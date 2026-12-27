import Foundation

/// How often the room is drawn. Full speed only when something moves fast enough to need it.
enum Pace: Equatable {
    case full, calm, still

    /// About 60 or 30, but always an even share of what the display does. A 110 Hz display can show 55, never 60.
    func rate(_ most: Double) -> Double {
        let goal = switch self { case .full: most; case .calm: 60.0; case .still: 30.0 }
        return most / max(1, (most / goal - 0.01).rounded(.up))
    }

    /// Words and beats need every frame. A slow drift doesn't, and a settled pause needs almost nothing.
    static func pick(wordsMove: Bool, sinceBeat: TimeInterval, isFading: Bool, unchanged: TimeInterval, hears: Bool, quiet: TimeInterval) -> Pace {
        if unchanged > 1 { return .still }
        // Staying at full speed for a second after a beat keeps the display from changing speed again and again.
        if wordsMove || sinceBeat < 1 || isFading { return .full }
        // Without the sound there's no telling whether it's quiet.
        return hears && quiet > 3 ? .still : .calm
    }
}
