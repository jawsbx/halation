import Foundation

/// Plays scripted songs from a file, so the app can be tested without Spotify.
final class FakeSpotifyLink: SpotifyLink, @unchecked Sendable {
    struct Song: Codable { var id, title, artist, album, albumArtist: String; var length: TimeInterval; var cover: String? }

    let readings: AsyncStream<SpotifyState>
    private let output: AsyncStream<SpotifyState>.Continuation
    private let songs: [Song]
    private let now: @Sendable () -> TimeInterval
    private let queue = DispatchQueue(label: "halation.fake-spotify")
    private var index = 0, base: TimeInterval = 0, since: TimeInterval, isPlaying = true, timer: DispatchSourceTimer?

    /// Shows this instead of a song, for trying out every message.
    private var fixed: SpotifyState?
    func show(_ state: SpotifyState?) { queue.sync { fixed = state; publish() } }

    init(songs: [Song], now: @escaping @Sendable () -> TimeInterval = MacClock.now) {
        (readings, output) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
        self.songs = songs; self.now = now; since = now()
    }

    convenience init(file: URL) throws { self.init(songs: try JSONDecoder().decode([Song].self, from: Data(contentsOf: file))) }

    func start() {
        queue.sync {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 1)
            timer.setEventHandler { [weak self] in self?.publish() }
            timer.resume()
            self.timer = timer
        }
    }

    func askPermission() { queue.sync { if fixed == .notAsked { fixed = nil }; publish() } }
    func stop() { queue.sync { timer?.cancel(); timer = nil } }

    func send(_ command: SpotifyCommand) {
        queue.sync {
            let place = position()
            switch command {
            case .playPause: isPlaying.toggle(); set(place)
            case .play: isPlaying = true; set(place)
            case .pause: isPlaying = false; set(place)
            case .next: index = (index + 1) % songs.count; set(0)
            case .previous: if place <= 3 { index = (index + songs.count - 1) % songs.count }; set(0)
            case .jump(let to): set(to)
            }
            publish()
        }
    }

    private func set(_ position: TimeInterval) { base = position; since = now() }
    private func position() -> TimeInterval { base + (isPlaying ? now() - since : 0) }

    private func publish() {
        if let fixed { output.yield(fixed); return }
        guard !songs.isEmpty else { output.yield(.nothing); return }
        while position() >= songs[index].length { let extra = position() - songs[index].length; index = (index + 1) % songs.count; set(extra) }
        let song = songs[index]
        output.yield(.item(NowPlaying(id: song.id, title: song.title, artist: song.artist, album: song.album, albumArtist: song.albumArtist, length: song.length,
                                      coverURL: song.cover.flatMap { Bundle.main.url(forResource: $0, withExtension: "jpg") }, state: isPlaying ? .playing : .paused, position: position(), readAt: now())))
    }
}
