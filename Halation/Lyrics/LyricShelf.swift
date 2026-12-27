import Foundation
import Observation
import OSLog

/// Holds the words for the song that's playing. Looking them up never holds anything else up.
@MainActor @Observable final class LyricShelf {
    enum State: Equatable { case off, looking, noAnswer, none, instrumental, ready }

    private(set) var state = State.looking
    private(set) var sheet: LyricSheet? { didSet { version += 1 } }
    /// Goes up whenever the words change.
    private(set) var version = 0
    private(set) var picked = 0
    private(set) var count = 0
    @ObservationIgnored private var song: LyricSong?
    @ObservationIgnored private var choices: [LyricMatch.Choice] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var triedAt = -Double.infinity
    @ObservationIgnored private var isWorking = false
    @ObservationIgnored private let saved: (LyricSong) async -> LyricsFinder.Found?
    @ObservationIgnored private let find: (LyricSong) async throws -> LyricsFinder.Found
    @ObservationIgnored private let wait: Duration
    @ObservationIgnored let settings: Settings
    @ObservationIgnored private let log = Logger(subsystem: "local.halation.app", category: "lyrics")

    convenience init(finder: LyricsFinder = LyricsFinder(), wait: Duration = .milliseconds(500), settings: Settings = .shared) {
        self.init(wait: wait, settings: settings, saved: { await finder.saved($0) }, find: { try await finder.find($0) })
    }
    init(wait: Duration, settings: Settings = .shared, saved: @escaping (LyricSong) async -> LyricsFinder.Found?, find: @escaping (LyricSong) async throws -> LyricsFinder.Found) {
        self.wait = wait; self.settings = settings; self.saved = saved; self.find = find
    }

    static func song(_ item: NowPlaying) -> LyricSong? {
        guard item.kind == .song || item.kind == .localFile, !item.title.isEmpty, !item.artist.isEmpty else { return nil }
        return LyricSong(id: item.id, title: item.title, artist: item.artist, album: item.album, length: item.length)
    }

    /// Call it as often as you like. It only starts work when something changed.
    func follow(_ item: NowPlaying) {
        let new = Self.song(item)
        if new?.id != song?.id || (new == nil && state != .none) {
            stop(); clear(new == nil ? .none : .looking)
            song = new
            if new != nil { start(isRetry: false) }
        } else if !isWorking, new != nil {
            if state == .noAnswer, MacClock.now() - triedAt > 20 { start(isRetry: true) }
            if state == .off, settings.looksUpLyrics { start(isRetry: false) }
        }
    }

    /// Stops asking. Words that were already saved can still be shown.
    func lookUpChanged() {
        guard song != nil else { return }
        if !settings.looksUpLyrics, isWorking { stop(); state = .off } else if settings.looksUpLyrics, state == .off { start(isRetry: false) }
    }

    /// The next different set of words for this song. Remembered for next time.
    func tryOther() {
        guard let song, choices.count > 1 else { return }
        show((picked + 1) % choices.count)
        settings.lyricChoices[song.id] = picked == 0 ? nil : choices[picked].record
    }

    private func stop() { work?.cancel(); work = nil; isWorking = false }
    private func clear(_ new: State) { sheet = nil; choices = []; picked = 0; count = 0; state = new }

    private func start(isRetry: Bool) {
        guard let song else { return }
        isWorking = true
        if !isRetry { state = .looking }
        work = Task { [weak self, wait, saved, find] in
            var found = await saved(song)
            if found == nil, self?.settings.looksUpLyrics == true {
                // Skipping through songs shouldn't send a request for each one.
                try? await Task.sleep(for: wait)
                if !Task.isCancelled { found = try? await find(song) }
            }
            guard !Task.isCancelled, let self, self.song == song else { return }
            isWorking = false
            triedAt = MacClock.now()
            guard let found else { state = settings.looksUpLyrics ? .noAnswer : .off; return }
            choices = found.choices; count = choices.count
            if choices.isEmpty { state = found.isInstrumental ? .instrumental : .none; return }
            show(settings.lyricChoices[song.id].flatMap { id in choices.firstIndex { $0.record == id } } ?? 0)
        }
    }

    private func show(_ index: Int) {
        guard let song else { return }
        let choice = choices[index]
        picked = index
        sheet = LyricSheet(choice.isLRC ? LyricsReader.lrc(choice.text) : LyricsReader.lyricsfile(choice.text), length: song.length)
        state = sheet == nil ? .none : .ready
        if let sheet { log.notice("ready, \(sheet.timing.rawValue, privacy: .public), \(sheet.phrases.count, privacy: .public) phrases, choice \(index + 1, privacy: .public) of \(self.count, privacy: .public)") }
    }

    /// For the debug panel. Says how the words were timed, never what they are.
    var summary: String {
        switch state {
        case .off: "Look Up Lyrics is off"
        case .looking: "Looking"
        case .noAnswer: "No answer, trying again soon"
        case .none: "None found"
        case .instrumental: "Instrumental"
        case .ready: "\(sheet?.timing.rawValue ?? ""), choice \(picked + 1) of \(count)"
        }
    }
}
