import Foundation

/// One word, or one part of a word, with the moment it's sung.
struct LyricWord: Equatable, Sendable {
    var text: String
    var start, end: TimeInterval
    /// Worked out from the line's timing, so it may be slightly off. Never gets the held-note glow.
    var isEstimated = false
    /// False when nothing says where the note stops.
    var endIsKnown = false
    /// No space before the next word, as in "la-la" or Japanese.
    var joinsNext = false
}

enum PhraseSize: Double, Sendable { case normal = 94, short = 124, held = 164 }

/// What's on screen at once: a few words on one line.
struct Phrase: Equatable, Sendable {
    var words: [LyricWord]
    var size = PhraseSize.normal
    var start: TimeInterval { words.first?.start ?? 0 }
    var end: TimeInterval { words.last?.end ?? 0 }
}

/// What the words should show at one moment.
struct LyricMoment: Equatable, Sendable {
    var phrase: Phrase, previous: Phrase?
    var started: Int            // how many words have begun
    var isSinging: Bool         // whether the latest of them is still going
}

/// A whole song's words, ready to follow the clock.
struct LyricSheet: Equatable, Sendable {
    enum Timing: String, Codable, Sendable { case words = "Word timing", lines = "Line timing, words estimated" }
    static let early = 0.1, oldLineStays = 1.5, gapLength = 5.0

    let timing: Timing
    let phrases: [Phrase]

    /// Stretches with no singing, for choosing scenes. Includes the start and end of the song.
    func gaps(length: TimeInterval) -> [ClosedRange<TimeInterval>] {
        var found: [ClosedRange<TimeInterval>] = [], from = 0.0
        for phrase in phrases {
            if phrase.start - from >= Self.gapLength { found.append(from...phrase.start) }
            from = max(from, phrase.end)
        }
        if length - from >= Self.gapLength { found.append(from...length) }
        return found
    }

    /// The newest phrase on screen. It's due slightly before its first word.
    func lastBegun(at time: TimeInterval) -> Int? {
        var low = 0, high = phrases.count
        while low < high { let mid = (low + high) / 2; if phrases[mid].start - Self.early <= time { low = mid + 1 } else { high = mid } }
        return low > 0 ? low - 1 : nil
    }

    /// `nil` when nobody is singing, so the song's title can take the space.
    func moment(at time: TimeInterval) -> LyricMoment? {
        guard let low = lastBegun(at: time).map({ $0 + 1 }) else { return nil }
        let phrase = phrases[low - 1], next = low < phrases.count ? phrases[low].start : .infinity
        if time > phrase.end + Self.oldLineStays, next - phrase.end >= Self.gapLength { return nil }
        let started = phrase.words.prefix { $0.start <= time }.count
        let old = low > 1 && time < phrase.start + Self.oldLineStays && phrase.start - phrases[low - 2].end < Self.gapLength ? phrases[low - 2] : nil
        return LyricMoment(phrase: phrase, previous: old, started: started, isSinging: started > 0 && time < phrase.words[started - 1].end)
    }
}
