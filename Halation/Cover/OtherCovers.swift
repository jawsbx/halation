import Foundation
import ImageIO
import OSLog

/// Finds other official covers of an album, in the free MusicBrainz and Cover Art Archive libraries.
/// Runs behind everything else, and saves what it finds, including nothing.
actor OtherCovers {
    struct Album: Hashable, Sendable {
        var artist, title: String
        var key: String { OtherCovers.plain(artist) + "|" + OtherCovers.plain(title) }
    }
    private struct Saved: Codable { var version = 1, date: Date, covers: [URL] }

    private let folder: URL
    private let fetch: @Sendable (URL) async throws -> Data
    private let gap: Duration
    private var lastRequest: ContinuousClock.Instant?
    private let log = Logger(subsystem: "local.halation.app", category: "covers")

    init(folder: URL = URL.cachesDirectory.appending(path: "Halation/covers/albums"), gap: Duration = .milliseconds(1100), fetch: @escaping @Sendable (URL) async throws -> Data = CoverStore.download) {
        self.folder = folder; self.gap = gap; self.fetch = fetch
    }

    /// Up to three covers that look clearly different from Spotify's.
    func find(_ album: Album, spotify picture: CGImage) async -> [URL] {
        guard !album.artist.isEmpty, !album.title.isEmpty else { return [] }
        let file = folder.appending(path: CoverStore.name(album.key) + ".json")
        if let saved = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Saved.self, from: $0) }), saved.version == 1,
           !saved.covers.isEmpty || saved.date.timeIntervalSinceNow > -30 * 86400 { return saved.covers }
        do {
            let found = try await search(album, picture)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(Saved(date: Date(), covers: found)).write(to: file, options: .atomic)
            log.notice("other covers: \(found.count, privacy: .public)")
            return found
        } catch {
            // A busy or missing server isn't an answer, so nothing is saved.
            log.notice("other covers: no answer")
            return []
        }
    }

    private struct Groups: Decodable {
        struct Credit: Decodable { var name: String }
        struct Group: Decodable { var id, title: String; var credit: [Credit]?; enum CodingKeys: String, CodingKey { case id, title, credit = "artist-credit" } }
        var groups: [Group]
        enum CodingKeys: String, CodingKey { case groups = "release-groups" }
    }
    private struct Releases: Decodable {
        struct Art: Decodable { var front: Bool }
        struct Medium: Decodable { var format: String? }
        struct Release: Decodable { var id: String; var status, country: String?; var media: [Medium]?; var art: Art?; enum CodingKeys: String, CodingKey { case id, status, country, media, art = "cover-art-archive" } }
        var releases: [Release]
    }

    private func search(_ album: Album, _ spotify: CGImage) async throws -> [URL] {
        let title = Self.clean(album.title)
        func quoted(_ text: String) -> String { "\"" + text.replacing("\\", with: "").replacing("\"", with: "") + "\"" }
        let groups = try JSONDecoder().decode(Groups.self, from: try await ask("release-group/", ["query": "releasegroup:\(quoted(title)) AND artist:\(quoted(album.artist))", "limit": "8"])).groups
        let wanted = Self.plain(title), artist = Self.plain(album.artist)
        // Only a close match on both. A wrong album is worse than none.
        guard let group = groups.first(where: { g in
            let names = (g.credit ?? []).map { Self.plain($0.name) }
            return Self.plain(Self.clean(g.title)) == wanted && (names.joined() == artist || names.contains { !$0.isEmpty && ($0 == artist || artist.hasPrefix($0)) })
        }) else { return [] }
        let all = try JSONDecoder().decode(Releases.self, from: try await ask("release", ["release-group": group.id, "inc": "media", "limit": "100"])).releases
        let withArt = all.filter { $0.art?.front == true && ($0.status == nil || $0.status == "Official") }
        // Different countries and formats first, because those are likeliest to look different.
        var seen = Set<String>(), first: [Releases.Release] = [], rest: [Releases.Release] = []
        for r in withArt { if seen.insert("\(r.country ?? "")|\(r.media?.first?.format ?? "")").inserted { first.append(r) } else { rest.append(r) } }
        var kept = [Shape(spotify)].compactMap(\.self), covers: [URL] = []
        guard !kept.isEmpty else { return [] }
        for r in (first + rest).prefix(12) {
            try Task.checkCancellation()
            guard covers.count < 3, let small = URL(string: "https://coverartarchive.org/release/\(r.id)/front-250"), let data = try? await fetch(small),
                  let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let shape = Shape(image) else { continue }
            guard shape.isCleanSquare, !kept.contains(where: shape.isLike) else { continue }
            kept.append(shape)
            covers.append(URL(string: "https://coverartarchive.org/release/\(r.id)/front-1200")!)
        }
        return covers
    }

    /// One request at a time, never more than one a second. A busy server gets three more tries.
    private func ask(_ path: String, _ parts: [String: String]) async throws -> Data {
        var address = URLComponents(string: "https://musicbrainz.org/ws/2/" + path)!
        address.queryItems = (parts.sorted { $0.key < $1.key } + [("fmt", "json")]).map { URLQueryItem(name: $0.0, value: $0.1) }
        for attempt in 0... {
            while let last = lastRequest, ContinuousClock.now - last < gap { try await Task.sleep(until: last + gap) }
            lastRequest = .now
            do { return try await fetch(address.url!) } catch {
                if attempt == 3 || Task.isCancelled { throw error }
                try await Task.sleep(for: gap * (2 << attempt))
            }
        }
        throw CancellationError()
    }

    // MARK: Comparing names

    /// Drops extras such as "(Deluxe Edition)" and "- 2011 Remaster".
    static func clean(_ title: String) -> String {
        let extra = "deluxe|remaster|remastered|expanded|anniversary|edition|version|bonus|explicit|reissue|collector|- single|- ep"
        var text = title
        text.replace(try! Regex("\\s*[\\(\\[][^\\)\\]]*(\(extra))[^\\)\\]]*[\\)\\]]").ignoresCase(), with: "")
        text.replace(try! Regex("\\s+-\\s+([^-]*(\(extra))[^-]*|single|ep)$").ignoresCase(), with: "")
        let done = text.trimmingCharacters(in: .whitespaces)
        return done.isEmpty ? title : done
    }
    static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en")).replacing("&", with: "and")
            .replacing("ø", with: "o").replacing("æ", with: "ae").replacing("œ", with: "oe").replacing("ł", with: "l").replacing("đ", with: "d").replacing("ß", with: "ss")
        let letters = String(folded.unicodeScalars.filter(CharacterSet.alphanumerics.contains))
        return letters.isEmpty ? folded.trimmingCharacters(in: .whitespaces) : letters
    }
}

/// A tiny copy of a cover, for telling whether two of them are really the same picture.
struct Shape: Sendable {
    private let light: [Float], edges: [Float], ratio: Double, dark: [Float]
    private static let side = 24

    init?(_ image: CGImage) {
        guard let p = Pixels(image, side: Self.side) else { return nil }
        let n = Self.side, raw = (0..<n * n).map { 0.3 * p.red[$0] + 0.59 * p.green[$0] + 0.11 * p.blue[$0] }
        ratio = Double(image.width) / Double(image.height)
        let mean = raw.reduce(0, +) / Float(raw.count), spread = max(0.03, (raw.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(raw.count)).squareRoot())
        light = raw.map { ($0 - mean) / spread }
        edges = (0..<n * n).map { i in i % n == n - 1 || i / n == n - 1 ? 0 : abs(raw[i + 1] - raw[i]) + abs(raw[i + n] - raw[i]) }
        // How even each outer column is. Case edges and side strips are one flat colour from top to bottom.
        dark = [0, 1, n - 2, n - 1].map { x in
            let c = (0..<n).map { raw[$0 * n + x] }, m = c.reduce(0, +) / Float(n)
            return (c.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Float(n)).squareRoot()
        } + [0, 2, n - 3, n - 1].map { x in (0..<n).reduce(Float(0)) { $0 + raw[$1 * n + x] } / Float(n) }
    }

    /// Nearly square, with no plain strip down just one side.
    var isCleanSquare: Bool {
        guard abs(ratio - 1) < 0.04 else { return false }
        let left = dark[0] < 0.02 && abs(dark[4] - dark[5]) > 0.12, right = dark[3] < 0.02 && abs(dark[7] - dark[6]) > 0.12
        return left == right
    }

    /// Compares shapes, so a sticker, a tint or a slightly different crop still counts as the same cover.
    func isLike(_ other: Shape) -> Bool {
        let n = Self.side
        func match(_ a: [Float], _ b: [Float], _ dx: Int, _ dy: Int) -> Float {
            var ab: Float = 0, aa: Float = 0, bb: Float = 0
            for y in max(0, dy)..<min(n, n + dy) { for x in max(0, dx)..<min(n, n + dx) { let p = a[y * n + x], q = b[(y - dy) * n + x - dx]; ab += p * q; aa += p * p; bb += q * q } }
            return ab / max(0.0001, (aa * bb).squareRoot())
        }
        var best: Float = -1
        for dy in -1...1 { for dx in -1...1 { best = max(best, match(light, other.light, dx, dy) * 0.6 + match(edges, other.edges, dx, dy) * 0.4) } }
        return best > 0.74
    }
}
