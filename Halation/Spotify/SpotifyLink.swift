import Foundation

enum PlayState: Equatable, Sendable { case playing, paused }

/// What sort of thing is playing, told apart by the start of its Spotify ID.
enum ItemKind: Equatable, Sendable {
    case song, localFile, advert, podcast

    init(id: String) {
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count > 1 && parts[0] == "spotify" ? parts[1] : "" {
        case "ad": self = .advert
        case "episode", "show", "chapter": self = .podcast
        case "local": self = .localFile
        default: self = .song
        }
    }
}

struct NowPlaying: Equatable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var length: TimeInterval      // seconds, converted on arrival
    var coverURL: URL?
    var state: PlayState
    var position: TimeInterval
    var readAt: TimeInterval      // MacClock time of this reading

    var kind: ItemKind { ItemKind(id: id) }
}

enum SpotifyState: Equatable, Sendable {
    case missing                  // Spotify isn't on this Mac
    case closed                   // Spotify isn't open
    case notAsked                 // macOS will ask you, but only after you press a button
    case asking                   // macOS is asking you for permission
    case refused                  // you said no, or it's turned off in System Settings
    case nothing                  // open, but nothing is loaded
    case item(NowPlaying)
}

enum SpotifyCommand: Equatable, Sendable { case playPause, play, pause, next, previous, jump(TimeInterval) }

/// The only way the app talks to Spotify. The real link and the pretend one both follow it.
protocol SpotifyLink: AnyObject, Sendable {
    /// Every reading, whether or not anything changed. For one listener.
    var readings: AsyncStream<SpotifyState> { get }
    func start()
    func stop()
    /// Lets macOS ask for permission, if it hasn't yet.
    func askPermission()
    func send(_ command: SpotifyCommand)
}

/// Seconds on the Mac's own steady clock. It never jumps when the date or time zone changes.
enum MacClock {
    static func now() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000 }
}
