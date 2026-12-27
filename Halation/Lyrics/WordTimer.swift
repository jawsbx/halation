import Foundation
import NaturalLanguage

/// Turns written lines into words with times, estimating only what's missing.
enum WordTimer {
    static let shortest = 0.12, syllable = 0.45

    static func words(_ lines: [TimedLine], length: TimeInterval) -> (timing: LyricSheet.Timing, lines: [[LyricWord]]) {
        let lines = lines.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
        let useParts = isTrustworthy(lines)
        var out: [[LyricWord]] = [], timed = 0, sung = 0
        for (i, line) in lines.enumerated() {
            guard isSung(line.text.isEmpty ? line.parts.map(\.text).joined() : line.text), line.start < (length > 0 ? length : .infinity) else { continue }
            // An empty line is written to say where the one before it stops.
            let next = lines[(i + 1)...].first { $0.start > line.start + 0.05 }?.start ?? (length > 0 ? length : .infinity)
            let own = line.end.flatMap { $0 > line.start && $0 < next - 0.03 ? $0 : nil }
            sung += 1
            if useParts, !line.parts.isEmpty { timed += 1; out.append(join(line.parts, end: own, next: next)) } else {
                let texts = pieces(line.text), need = texts.reduce(0) { $0 + syllables($1.text) } * syllable
                out.append(share(texts, from: line.start, to: own ?? min(next, line.start + need)))
            }
        }
        return (timed * 2 > sung ? .words : .lines, out.filter { !$0.isEmpty })
    }

    /// Some files have words bunched together a few milliseconds apart. Sharing out the line looks better than that.
    static func isTrustworthy(_ lines: [TimedLine]) -> Bool {
        let steps = lines.flatMap { line in zip(line.parts, line.parts.dropFirst()).map { $1.start - $0.start } }
        guard !steps.isEmpty else { return true }
        return Double(steps.count { $0 < 0.04 }) < 0.3 * Double(steps.count)
    }

    /// Leaves out music notes, section names and credits.
    static func isSung(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { return false }
        if text.hasPrefix("["), text.hasSuffix("]") { return false }
        return (try? /(作词|作詞|作曲|编曲|編曲|制作人|(lyrics?|written|composed|produced|music|arranged)(\s+by)?)\s*[:：].*/.ignoresCase().wholeMatch(in: text)) == nil
    }

    private static func join(_ parts: [TimedLine.Part], end own: TimeInterval?, next: TimeInterval) -> [LyricWord] {
        var out: [LyricWord] = []
        let parts = parts.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
        for (i, part) in parts.enumerated() {
            let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if part.text.first?.isWhitespace == true, !out.isEmpty { out[out.count - 1].joinsNext = false }
            guard !text.isEmpty else { continue }
            let need = syllables(text) * syllable
            var end: TimeInterval, known = true
            if let own = part.end, own >= part.start { end = own }
            else if i + 1 < parts.count { end = parts[i + 1].start; known = false /* It could be a note or a silence. */ }
            else if let own, own > part.start { end = own }
            else { end = min(next, part.start + max(0.3, need)); known = false }
            end = max(end, part.start + 0.02)
            let texts = pieces(text)
            var made = texts.count == 1 ? [LyricWord(text: text, start: part.start, end: end, endIsKnown: known)] : share(texts, from: part.start, to: end)
            // The first piece begins exactly when the file says.
            if texts.count > 1 { made[0].isEstimated = false }
            made[made.count - 1].endIsKnown = known
            made[made.count - 1].joinsNext = part.text.last?.isWhitespace == false && i + 1 < parts.count
            out += made
        }
        return out
    }

    /// Shares a stretch of time by syllables, with a shortest length for each word.
    static func share(_ texts: [(text: String, joinsNext: Bool)], from: TimeInterval, to: TimeInterval) -> [LyricWord] {
        guard !texts.isEmpty else { return [] }
        let total = max(0.05, to - from), weights = texts.map { syllables($0.text) }, n = Double(texts.count)
        var sizes = [Double](repeating: total / n, count: texts.count)
        if total > n * shortest {
            var small = Set<Int>()
            while true {
                let left = total - Double(small.count) * shortest, sum = weights.indices.filter { !small.contains($0) }.reduce(0) { $0 + weights[$1] }
                for i in weights.indices { sizes[i] = small.contains(i) ? shortest : left * weights[i] / sum }
                let new = sizes.indices.filter { !small.contains($0) && sizes[$0] < shortest }
                if new.isEmpty { break }
                small.formUnion(new)
            }
        }
        var at = from
        return texts.enumerated().map { i, piece in defer { at += sizes[i] }; return LyricWord(text: piece.text, start: at, end: at + sizes[i], isEstimated: true, joinsNext: piece.joinsNext) }
    }

    // MARK: Words and syllables

    /// Chinese, Japanese, Thai and similar, which are written without spaces and can break almost anywhere.
    static func isDense(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return (0x0E00...0x0EFF).contains(v) || (0x1000...0x109F).contains(v) || (0x1780...0x17FF).contains(v) || (0x2E80...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v) || (0x20000...0x3FFFF).contains(v)
    }

    static func pieces(_ text: String) -> [(text: String, joinsNext: Bool)] {
        text.split(whereSeparator: \.isWhitespace).flatMap { chunk -> [(text: String, joinsNext: Bool)] in
            guard chunk.count > 3, chunk.contains(where: isDense) else { return [(String(chunk), false)] }
            let chunk = String(chunk), finder = NLTokenizer(unit: .word)
            finder.string = chunk
            // Each piece runs up to the next one, so punctuation stays with the word before it.
            var starts = finder.tokens(for: chunk.startIndex..<chunk.endIndex).map(\.lowerBound)
            if starts.isEmpty { return [(chunk, false)] }
            starts[0] = chunk.startIndex
            return starts.indices.map { i in (String(chunk[starts[i]..<(i + 1 < starts.count ? starts[i + 1] : chunk.endIndex)]), i + 1 < starts.count) }
        }
    }

    static func syllables(_ text: String) -> Double {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let vowels = Set("aeiouyаеиоуыэюяіαεηιουω")
        var count = 0.0, wasVowel = false, letters = 0, other = 0.0
        for c in plain {
            if isDense(c) || (0xAC00...0xD7AF).contains(c.unicodeScalars.first!.value) { count += c.isLetter ? 1 : 0; wasVowel = false; continue }
            if c.isNumber { count += 1; wasVowel = false; continue }
            guard c.isLetter else { if c != "'" && c != "’" { wasVowel = false }; continue }
            letters += 1
            let isVowel = vowels.contains(c)
            if isVowel, !wasVowel { count += 1 }
            if !isVowel, !c.isASCII { other += 0.4 }
            wasVowel = isVowel
        }
        let ending = plain.filter(\.isLetter)
        if count > 1, letters > 3, ending.hasSuffix("e"), !ending.hasSuffix("le"), !ending.hasSuffix("ee") { count -= 1 }
        return max(1, count > 0 ? count : other.rounded())
    }
}
