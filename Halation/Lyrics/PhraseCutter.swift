import Foundation

/// Cuts sung lines into short phrases that fit on screen in large type.
enum PhraseCutter {
    static let ideal = 14.0

    static func cut(_ lines: [[LyricWord]]) -> [Phrase] { lines.flatMap(cut) }

    /// Wide letters, such as Chinese, take the room of two.
    static func width(_ text: String) -> Double { text.reduce(0) { $0 + (WordTimer.isDense($1) || (0xAC00...0xD7AF).contains($1.unicodeScalars.first!.value) ? 2 : 1) } }

    /// Tries every way of cutting the line and keeps the best one.
    static func cut(_ words: [LyricWord]) -> [Phrase] {
        let n = words.count
        guard n > 0 else { return [] }
        var best = [Double](repeating: .infinity, count: n + 1), from = [Int](repeating: 0, count: n + 1)
        best[0] = 0
        for end in 1...n {
            let joint = end == n ? 0 : breakCost(words, end)
            guard joint < .infinity else { continue }
            var size = 0.0
            for start in stride(from: end - 1, through: 0, by: -1) {
                size += width(words[start].text) + (start < end - 1 && !words[start].joinsNext ? 1 : 0)
                if size > 60, start < end - 1 { break }
                let cost = best[start] + joint + phraseCost(words[start..<end], size)
                if cost < best[end] { best[end] = cost; from[end] = start }
            }
        }
        var out: [Phrase] = [], end = n
        while end > 0 { let part = Array(words[from[end]..<end]); out.append(Phrase(words: part, size: size(part))); end = from[end] }
        return out.reversed()
    }

    private static func phraseCost(_ part: ArraySlice<LyricWord>, _ size: Double) -> Double {
        let over = max(0, size - ideal), time = part.last!.end - part.first!.start
        // A phrase needs about 0.7 seconds, or it's gone before you've read it.
        var cost = 1.5 * over * over + 0.9 * max(0, 9 - size) + 25 * max(0, 0.7 - time)
        if part.count == 1, part.first!.text.count(where: \.isLetter) <= 1, !part.first!.text.contains(where: WordTimer.isDense) { cost += 100 }
        return cost
    }

    /// Low where the singer pauses or the sentence does. Never inside a word.
    private static func breakCost(_ words: [LyricWord], _ i: Int) -> Double {
        let word = words[i - 1], next = words[i]
        if word.joinsNext, !(word.text.last.map(WordTimer.isDense) ?? false), !(next.text.first.map(WordTimer.isDense) ?? false) { return .infinity }
        // Most words have no written end, so a pause is whatever is left after a normal length for that word.
        let pause = max(0, next.start - min(word.end, word.start + WordTimer.syllables(word.text) * WordTimer.syllable))
        var cost = 3 - 8 * min(1.2, pause)
        if let last = word.text.last, ",.;:!?…、。，！？".contains(last) { cost -= 3 }
        if word.text.count(where: \.isLetter) <= 1, !word.text.contains(where: WordTimer.isDense) { cost += 6 }
        return cost
    }

    private static func size(_ words: [LyricWord]) -> PhraseSize {
        let wide = words.reduce(0) { $0 + width($1.text) }
        if words.count == 1, let word = words.first, !word.isEstimated, word.endIsKnown, word.end - word.start >= 0.9, wide <= 9 { return .held }
        return words.count <= 2 && wide <= 9 ? .short : .normal
    }
}

extension LyricSheet {
    /// `nil` when there's nothing with times in it.
    init?(_ lines: [TimedLine], length: TimeInterval) {
        let (timing, words) = WordTimer.words(lines, length: length), phrases = PhraseCutter.cut(words).sorted { $0.start < $1.start }
        guard !phrases.isEmpty else { return nil }
        self.init(timing: timing, phrases: phrases)
    }
}
