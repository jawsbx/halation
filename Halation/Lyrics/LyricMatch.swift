import Foundation

struct LyricSong: Hashable, Sendable {
    var id, title, artist, album: String
    var length: TimeInterval
}

/// One answer from LRCLIB. Volunteers write these, so any part may be missing.
struct LyricRecord: Decodable, Sendable {
    var id: Int
    var trackName, artistName, albumName: String?
    var duration: Double?
    var instrumental, hasWordSync: Bool?
    var syncedLyrics, lyricsfile: String?
}

/// Decides which records are really this song, and which is best. Wrong words are worse than none.
enum LyricMatch {
    /// Something that can be shown. Saved in this order, best first.
    struct Choice: Codable, Equatable, Sendable { var record: Int, timing: LyricSheet.Timing, isLRC: Bool, text: String }

    static func rank(_ found: [LyricRecord], exact: Int?, for song: LyricSong) -> [Choice] {
        struct Entry { var choice: Choice, off: Double, isExact, sameAlbum: Bool, key: [Int], copies = 1 }
        var entries: [Entry] = [], seen = Set<Int>()
        let album = OtherCovers.plain(OtherCovers.clean(song.album))
        for r in found where seen.insert(r.id).inserted && r.instrumental != true && fits(r, song) {
            guard let duration = r.duration else { continue }
            var lines = r.lyricsfile.map(LyricsReader.lyricsfile) ?? [], isLRC = false
            if lines.isEmpty, let lrc = r.syncedLyrics { lines = LyricsReader.lrc(lrc); isLRC = true }
            guard let sheet = LyricSheet(lines, length: song.length) else { continue }
            let choice = Choice(record: r.id, timing: sheet.timing, isLRC: isLRC, text: isLRC ? r.syncedLyrics! : r.lyricsfile!)
            // Many records are copies of each other. The times to a tenth of a second tell them apart.
            let key = [sheet.timing == .words ? 1 : 0] + sheet.phrases.flatMap { $0.words.map { Int(($0.start * 10).rounded()) } }
            entries.append(Entry(choice: choice, off: abs(duration - song.length), isExact: r.id == exact, sameAlbum: !album.isEmpty && OtherCovers.plain(OtherCovers.clean(r.albumName ?? "")) == album, key: key))
        }
        func order(_ e: Entry) -> [Double] {
            // Versions that differ by a second are often a third of a second out of step, so length comes before word timing beyond that.
            let near = e.off <= 1.05, isWords = e.choice.timing == .words
            return [isWords ? (near ? 0 : 2) : (near ? 1 : 3), e.off <= 0.75 ? 0 : e.off <= 1.05 ? 1 : 2, isWords || e.isExact ? 0 : 1, Double(-e.copies), e.sameAlbum ? 0 : 1, Double(e.choice.record)]
        }
        for i in entries.indices { entries[i].copies = entries.count { $0.key == entries[i].key } }
        var kept = Set<[Int]>()
        return entries.sorted { order($0).lexicographicallyPrecedes(order($1)) }.filter { kept.insert($0.key).inserted }.prefix(5).map(\.choice)
    }

    static func fits(_ r: LyricRecord, _ song: LyricSong) -> Bool {
        guard let title = r.trackName, let duration = r.duration, song.length <= 0 || abs(duration - song.length) <= 2 else { return false }
        return sameTitle(title, song.title) && sameArtist(r.artistName ?? "", song.artist)
            && versions(title, r.albumName ?? "") == versions(song.title, song.album)
    }

    // MARK: Titles

    // Never changes once made, so sharing it between threads is safe.
    nonisolated(unsafe) private static let kinds: [(String, Regex<AnyRegexOutput>)] = [
        ("live", "\\blive\\b|unplugged|\\bsessions?\\b|\\bconcert\\b"), ("remix", "remix|\\brework|\\bvip mix\\b|\\bflip\\b|\\bbootleg\\b"), ("acoustic", "acoustic|stripped|piano version"),
        ("instrumental", "instrumental"), ("karaoke", "karaoke|backing track"), ("demo", "\\bdemo\\b"), ("fast", "sped[ -]?up|speed up|nightcore"), ("slow", "slowed"),
        ("voice", "a ?cappella"), ("cover", "\\bcover\\b|tribute|originally performed"),
    ].map { ($0.0, try! Regex($0.1).ignoresCase()) }
    nonisolated(unsafe) private static let extra = try! Regex("\\b(feat|ft|featuring|with|prod|produced)\\b|remaster|deluxe|version|edition|bonus|explicit|clean|\\bmono\\b|stereo|\\bmix\\b|\\bedit\\b|anniversary|soundtrack|^from\\b|\\b(19|20)\\d\\d\\b|\\bsingle\\b").ignoresCase()

    /// The bracketed parts and "- something" endings of a title, and the title without them.
    private static func parts(_ title: String) -> (main: String, asides: [String]) {
        var main = title, asides: [String] = []
        for m in title.matches(of: /\s*[\(\[（【]([^\)\]）】]*)[\)\]）】]/) { asides.append(String(m.1)) }
        main.replace(/\s*[\(\[（【][^\)\]）】]*[\)\]）】]/, with: "")
        if let m = main.firstMatch(of: /\s+[-–—]\s+(.*)$/) { asides.append(String(m.1)); main = String(main[..<m.range.lowerBound]) }
        if let m = try? /\s(feat\.?|ft\.?|featuring)\s.*$/.ignoresCase().firstMatch(in: main) { main = String(main[..<m.range.lowerBound]) }
        return (main.trimmingCharacters(in: .whitespaces), asides)
    }

    /// Drops "feat." and "Remastered", and keeps brackets that belong to the title.
    static func clean(_ title: String) -> String {
        var out = title
        for m in title.matches(of: /\s*[\(\[（【]([^\)\]）】]*)[\)\]）】]/) where isExtra(String(m.1)) { out = out.replacing(m.0, with: "", maxReplacements: 1) }
        if let m = out.firstMatch(of: /\s+[-–—]\s+(.*)$/), isExtra(String(m.1)) { out = String(out[..<m.range.lowerBound]) }
        if let m = try? /\s(feat\.?|ft\.?|featuring)\s.*$/.ignoresCase().firstMatch(in: out) { out = String(out[..<m.range.lowerBound]) }
        out = out.trimmingCharacters(in: .whitespaces)
        return out.isEmpty ? title : out
    }
    private static func isExtra(_ text: String) -> Bool { text.contains(extra) || kinds.contains { text.contains($0.1) } }

    static func sameTitle(_ a: String, _ b: String) -> Bool {
        if OtherCovers.plain(clean(a)) == OtherCovers.plain(clean(b)) { return true }
        let x = OtherCovers.plain(parts(a).main), y = OtherCovers.plain(parts(b).main)
        return !x.isEmpty && x == y
    }

    /// "Live", "remix" and so on. The word only counts outside the main title, so a song called "Live Forever" is safe.
    static func versions(_ title: String, _ album: String) -> Set<String> {
        let asides = parts(title).asides
        var found = Set(kinds.filter { kind in asides.contains { $0.contains(kind.1) } }.map(\.0))
        if (try? /\blive (at|in|from|on)\b|[\(\[]live\b|\blive[\)\]]|unplugged|- live\b/.ignoresCase().firstMatch(in: album)) != nil { found.insert("live") }
        return found
    }

    static func sameArtist(_ record: String, _ artist: String) -> Bool {
        func plain(_ s: some StringProtocol) -> String { OtherCovers.plain(String(s).replacing(try! Regex("^\\s*the\\s+").ignoresCase(), with: "")) }
        let one = plain(artist), all = plain(record)
        guard !one.isEmpty, !all.isEmpty else { return false }
        if one == all { return true }
        let gap = /\s*[,;&\/+×、・]\s*|\s+(?:feat\.?|ft\.?|featuring|x|with|and|vs\.?)\s+/.ignoresCase()
        let names = record.split(separator: gap).map { plain($0) }, mine = artist.split(separator: gap).map { plain($0) }
        // "Tyler, The Creator" splits too, so the front of the whole name also counts.
        return names.contains(one) || mine.contains(all) || (mine.count > 1 && (all.hasPrefix(one) || names.first == mine.first))
    }
}
