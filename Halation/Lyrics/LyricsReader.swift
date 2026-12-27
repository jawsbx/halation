import Foundation

/// A line as written in the file, before any words are estimated.
struct TimedLine: Equatable, Sendable {
    struct Part: Equatable, Sendable { var text: String; var start: TimeInterval; var end: TimeInterval? }
    var text = "", start = 0.0, end: TimeInterval?, parts: [Part] = []
}

/// Reads the two formats LRCLIB uses. Anything it doesn't understand gives nothing, never a crash.
enum LyricsReader {
    static let largest = 2_000_000

    // MARK: Lyricsfile, a small part of YAML

    static func lyricsfile(_ text: String) -> [TimedLine] {
        guard text.utf8.count < largest else { return [] }
        // Swift counts a Windows line ending as one character, so it has to be named.
        let rows = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
        var lines: [TimedLine] = [], hasStart = false, inLines = false, version: String?, lineDash = -1, wordDash = -1, i = 0
        func finish() { if !lines.isEmpty, !hasStart { lines.removeLast() } }

        while i < rows.count {
            let row = rows[i]; i += 1
            var indent = row.prefix { $0 == " " }.count, rest = row.dropFirst(indent)
            if rest.isEmpty || rest.hasPrefix("#") || rest == "---" { continue }
            let isItem = rest.hasPrefix("- ")
            if indent == 0, !isItem {
                finish(); hasStart = true; lineDash = -1; wordDash = -1
                guard let (key, value) = pair(rest) else { continue }
                if key == "version" { version = scalar(value, rows, &i, 0) }
                inLines = key == "lines"
                continue
            }
            guard inLines else { continue }
            var isWord = false
            if isItem {
                if lineDash < 0 { lineDash = indent }
                if indent == lineDash { finish(); lines.append(TimedLine()); hasStart = false; wordDash = -1 }
                else if !lines.isEmpty { wordDash = indent; lines[lines.count - 1].parts.append(.init(text: "", start: -1)); isWord = true }
                let inner = rest.dropFirst(2), more = inner.prefix { $0 == " " }.count
                rest = inner.dropFirst(more); indent += 2 + more
            } else { isWord = wordDash >= 0 && indent > wordDash }
            guard !lines.isEmpty, let (key, raw) = pair(rest) else { continue }
            let value = scalar(raw, rows, &i, indent), last = lines.count - 1, word = lines[last].parts.count - 1
            func seconds() -> TimeInterval? { Double(value).flatMap { $0 >= 0 && $0 < 36_000_000 ? $0 / 1000 : nil } }
            switch (key, isWord && word >= 0) {
            case ("text", true): lines[last].parts[word].text = value
            case ("start_ms", true): if let s = seconds() { lines[last].parts[word].start = s }
            case ("end_ms", true): lines[last].parts[word].end = seconds()
            case ("text", false): lines[last].text = value
            case ("start_ms", false): if let s = seconds() { lines[last].start = s; hasStart = true }
            case ("end_ms", false): lines[last].end = seconds()
            default: break
            }
        }
        finish()
        guard version == nil || version == "1.0" else { return [] }
        for k in lines.indices { if lines[k].parts.contains(where: { $0.start < 0 }) { lines[k].parts = [] } }
        return lines
    }

    private static func pair(_ text: Substring) -> (String, Substring)? {
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let after = text[text.index(after: colon)...]
        guard after.isEmpty || after.hasPrefix(" ") else { return nil }
        return (String(text[..<colon]), after.drop { $0 == " " })
    }

    /// One value. It may be quoted, and may run over several rows.
    private static func scalar(_ first: Substring, _ rows: [Substring], _ i: inout Int, _ indent: Int) -> String {
        guard let mark = first.first else { return "" }
        if mark == "|" || mark == ">" {
            var parts: [Substring] = [], inner: Int?
            while i < rows.count {
                let row = rows[i], space = row.prefix { $0 == " " }.count
                if space == row.count { parts.append(""); i += 1; continue }
                guard space > indent || (inner != nil && space >= inner!) else { break }
                if inner == nil { inner = space }
                parts.append(row.dropFirst(min(space, inner!))); i += 1
            }
            return parts.joined(separator: mark == "|" ? "\n" : " ").trimmingCharacters(in: .newlines)
        }
        guard mark == "'" || mark == "\"" else {
            let end = first.range(of: " #")?.lowerBound ?? first.endIndex
            return first[..<end].trimmingCharacters(in: .whitespaces)
        }
        var out = "", chars = Array(first.dropFirst()), k = 0
        while true {
            while k < chars.count {
                let c = chars[k]; k += 1
                if c == mark {
                    if mark == "'", k < chars.count, chars[k] == "'" { out.append("'"); k += 1; continue }
                    return out
                }
                guard mark == "\"", c == "\\", k < chars.count else { out.append(c); continue }
                let e = chars[k]; k += 1
                switch e {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "x", "u", "U":
                    let count = e == "x" ? 2 : e == "u" ? 4 : 8, code = String(chars[k..<min(chars.count, k + count)])
                    k = min(chars.count, k + count)
                    if var value = UInt32(code, radix: 16) {
                        // Emoji can be written as two halves.
                        if value >> 10 == 0x36, k + 5 < chars.count, chars[k] == "\\", chars[k + 1] == "u", let low = UInt32(String(chars[k + 2..<k + 6]), radix: 16), low >> 10 == 0x37 { value = 0x10000 + (value & 0x3FF) << 10 + (low & 0x3FF); k += 6 }
                        if let s = Unicode.Scalar(value) { out.unicodeScalars.append(s) }
                    }
                default: out.append(e)
                }
            }
            // The closing quote is on a later row.
            guard i < rows.count else { return out }
            let next = rows[i].trimmingCharacters(in: .whitespaces); i += 1
            out += next.isEmpty ? "\n" : out.hasSuffix("\n") ? "" : " "
            chars = Array(next); k = 0
        }
    }

    // MARK: LRC

    static func lrc(_ text: String) -> [TimedLine] {
        guard text.utf8.count < largest else { return [] }
        let stamp = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/, inner = /<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>/
        func seconds(_ m: Substring, _ s: Substring, _ f: Substring?) -> TimeInterval { (Double(m) ?? 0) * 60 + (Double(s) ?? 0) + (f.flatMap { Double("0.\($0)") } ?? 0) }
        var lines: [TimedLine] = [], shift = 0.0
        for row in text.split(whereSeparator: \.isNewline) {
            var rest = row.drop { $0 == " " }, starts: [TimeInterval] = []
            // A positive offset means the words should come sooner.
            if let m = try? /\[offset:\s*([+-]?\d+)\s*\]/.ignoresCase().prefixMatch(in: rest) { shift = -(Double(m.1) ?? 0) / 1000; continue }
            while let m = try? stamp.prefixMatch(in: rest) { starts.append(seconds(m.1, m.2, m.3)); rest = rest[m.range.upperBound...] }
            guard !starts.isEmpty else { continue }
            var parts: [TimedLine.Part] = []
            let marks = rest.matches(of: inner)
            for (n, m) in marks.enumerated() {
                let end = n + 1 < marks.count ? marks[n + 1].range.lowerBound : rest.endIndex, word = String(rest[m.range.upperBound..<end]), at = seconds(m.1, m.2, m.3)
                if word.trimmingCharacters(in: .whitespaces).isEmpty { if !parts.isEmpty { parts[parts.count - 1].end = at } } else { parts.append(.init(text: word, start: at)) }
            }
            let plain = parts.isEmpty ? rest.replacing(inner, with: "").trimmingCharacters(in: .whitespaces) : parts.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            for start in starts { lines.append(TimedLine(text: plain, start: start, parts: starts.count == 1 ? parts : [])) }
        }
        for k in lines.indices {
            lines[k].start = max(0, lines[k].start + shift)
            for w in lines[k].parts.indices { lines[k].parts[w].start = max(0, lines[k].parts[w].start + shift); lines[k].parts[w].end = lines[k].parts[w].end.map { max(0, $0 + shift) } }
        }
        return lines.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
    }
}
