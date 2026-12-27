import Foundation
import OSLog

/// Finds a song's words in LRCLIB, a free library run by volunteers, and saves the answer, including "none".
/// Never writes a title or a word to the log.
actor LyricsFinder {
    struct Answer: Sendable { var data: Data, code: Int, retryAfter: TimeInterval? }
    struct Found: Sendable { var choices: [LyricMatch.Choice] = [], isInstrumental = false }
    enum Failure: Error { case badAnswer(Int), tooBusy }
    private struct Saved: Codable { var version = 1, date: Date, choices: [LyricMatch.Choice], isInstrumental: Bool }
    /// Skips a record it can't read instead of losing the whole list.
    private struct Maybe: Decodable { var record: LyricRecord?; init(from decoder: Decoder) throws { record = try? LyricRecord(from: decoder) } }

    private let folder: URL, limit: Int, gap: Duration
    private let fetch: @Sendable (URL) async throws -> Answer
    private var last: ContinuousClock.Instant?, quietUntil: ContinuousClock.Instant?, isBusy = false, queue: [CheckedContinuation<Void, Never>] = []
    private let log = Logger(subsystem: "local.halation.app", category: "lyrics")

    init(folder: URL = URL.cachesDirectory.appending(path: "Halation/lyrics"), limit: Int = 50_000_000, gap: Duration = .milliseconds(300), fetch: @escaping @Sendable (URL) async throws -> Answer = LyricsFinder.download) {
        self.folder = folder; self.limit = limit; self.gap = gap; self.fetch = fetch
    }

    static func download(_ url: URL) async throws -> Answer {
        var request = URLRequest(url: url)
        request.setValue("Halation/0.1", forHTTPHeaderField: "User-Agent")
        let (data, answer) = try await CoverStore.session.data(for: request)
        guard let http = answer as? HTTPURLResponse else { throw Failure.badAnswer(0) }
        return Answer(data: data, code: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
    }

    private func file(_ song: LyricSong) -> URL { folder.appending(path: CoverStore.name(song.id) + ".json") }

    func saved(_ song: LyricSong) -> Found? {
        let file = file(song)
        guard let old = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Saved.self, from: $0) }), old.version == 1,
              !old.choices.isEmpty || old.date.timeIntervalSinceNow > -7 * 86400 else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return Found(choices: old.choices, isInstrumental: old.isInstrumental)
    }

    /// Throws when there was no real answer, so a lost connection is never saved as "no lyrics".
    func find(_ song: LyricSong) async throws -> Found {
        // One song at a time, so requests never overlap.
        if isBusy { await withCheckedContinuation { queue.append($0) } } else { isBusy = true }
        defer { if queue.isEmpty { isBusy = false } else { queue.removeFirst().resume() } }
        try Task.checkCancellation()
        let began = MacClock.now(), clean = LyricMatch.clean(song.title)
        var records: [LyricRecord] = [], exact: LyricRecord?
        var parts = [("track_name", song.title), ("artist_name", song.artist)]
        if !song.album.isEmpty { parts.append(("album_name", song.album)) }
        if song.length >= 1, song.length <= 3600 { parts.append(("duration", String(format: "%.3f", song.length))) }
        if let data = try await ask("get", parts) { exact = try? JSONDecoder().decode(LyricRecord.self, from: data); if let exact { records.append(exact) } }
        records += try await search(clean, song.artist)
        var choices = LyricMatch.rank(records, exact: exact?.id, for: song)
        if choices.isEmpty, clean != song.title { records += try await search(song.title, song.artist); choices = LyricMatch.rank(records, exact: exact?.id, for: song) }
        let found = Found(choices: choices, isInstrumental: choices.isEmpty && records.contains { $0.instrumental == true && LyricMatch.fits($0, song) })
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(date: Date(), choices: choices, isInstrumental: found.isInstrumental)).write(to: file(song), options: .atomic)
        tidy()
        log.notice("found \(choices.count, privacy: .public) of \(records.count, privacy: .public), \(choices.first?.timing.rawValue ?? (found.isInstrumental ? "Instrumental" : "None"), privacy: .public), in \((MacClock.now() - began) * 1000, format: .fixed(precision: 0), privacy: .public) ms")
        return found
    }

    private func search(_ title: String, _ artist: String) async throws -> [LyricRecord] {
        guard let data = try await ask("search", [("track_name", title), ("artist_name", artist)]) else { return [] }
        return try JSONDecoder().decode([Maybe].self, from: data).compactMap(\.record)
    }

    /// `nil` means the library answered that it has nothing.
    private func ask(_ path: String, _ parts: [(String, String)]) async throws -> Data? {
        var address = URLComponents(string: "https://lrclib.net/api/" + path)!
        address.queryItems = parts.map { URLQueryItem(name: $0.0, value: $0.1) }
        // A plus sign is allowed in an address, but servers read it as a space.
        address.percentEncodedQuery = address.percentEncodedQuery?.replacing("+", with: "%2B")
        for attempt in 0... {
            if let quietUntil, ContinuousClock.now < quietUntil {
                guard quietUntil - ContinuousClock.now < .seconds(30) else { throw Failure.tooBusy }
                try await Task.sleep(until: quietUntil)
            }
            if let last, ContinuousClock.now - last < gap { try await Task.sleep(until: last + gap) }
            defer { last = .now }
            let answer = try await fetch(address.url!)
            switch answer.code {
            case 200: return answer.data
            case 404: return nil
            case 429, 503:
                // They ask for at least this long, plus a little that differs each time.
                quietUntil = .now + .seconds((answer.retryAfter ?? 2) * Double.random(in: 1.05...1.3))
                if attempt == 2 { throw Failure.tooBusy }
            default: throw Failure.badAnswer(answer.code)
            }
        }
        return nil
    }

    /// Removes the songs you haven't played for longest.
    private func tidy() {
        let files = FileManager.default, keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard var all = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys).filter({ $0.pathExtension == "json" }).map({ url in let about = try? url.resourceValues(forKeys: Set(keys)); return (url: url, date: about?.contentModificationDate ?? .distantPast, size: about?.fileSize ?? 0) }) else { return }
        var total = all.reduce(0) { $0 + $1.size }
        all.sort { $0.date < $1.date }
        while total > limit, all.count > 1 { let old = all.removeFirst(); try? files.removeItem(at: old.url); total -= old.size }
    }
}
