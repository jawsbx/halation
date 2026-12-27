import Foundation

/// What the room says: a song, or a message when there isn't one.
enum RoomContent: Equatable, Sendable {
    case song(id: String, title: String, artist: String)
    case message(title: String, help: String, fix: Fix? = nil)
    case setup                              // the first-time screen is drawn on top
}

/// What a button in a message or in setup does.
enum Fix: Equatable, Sendable {
    case openSpotify, allowSpotify, allowAudio, openAutomationSettings, openAudioSettings
    var title: String {
        switch self {
        case .openSpotify: "Open Spotify"
        case .allowSpotify: "Allow Spotify"
        case .allowAudio: "Allow audio"
        case .openAutomationSettings, .openAudioSettings: "Open System Settings"
        }
    }
}

/// The one dissolve. A spring with no bounce, so changing your mind halfway turns smoothly around.
struct Fade: Equatable, Sendable {
    static let speed = 4.0
    private(set) var value = 0.0, rate = 0.0
    init(_ value: Double = 0) { self.value = value }

    mutating func step(toward goal: Double, _ passed: TimeInterval) {
        let steps = max(1, Int((passed / 0.01).rounded(.up))), h = passed / Double(steps), w = Self.speed
        for _ in 0..<min(steps, 200) { rate += (w * w * (goal - value) - 2 * w * rate) * h; value += rate * h }
        value = min(1, max(0, value))
        if abs(goal - value) < 0.0005, abs(rate) < 0.005 { value = goal; rate = 0 }
    }
}

/// Decides which picture and words are on screen. It never draws, so it can be tested with made-up times.
struct RoomDirector {
    struct Showing: Equatable { var content: RoomContent, scene: RoomScene, art: String? }

    private(set) var shown: Showing?
    private(set) var art: CoverArt?         // stays the same until the next swap, so a late cut-out never pops in
    private(set) var fade = Fade(), artFade = Fade()
    /// Seconds since the last change finished.
    private(set) var settled: TimeInterval = 0

    /// `isReady` says whether the pictures for something are drawn yet. Returns true when it swapped.
    @discardableResult mutating func step(_ wanted: Showing, art new: CoverArt?, passed: TimeInterval, isReady: (Showing) -> Bool) -> Bool {
        guard let now = shown else { shown = wanted; art = new; artFade = Fade(new == nil ? 0 : 1); return true }
        var swapped = false, goal = wanted
        // A cover that's briefly missing doesn't take the picture away.
        if wanted.content == now.content, wanted.art == nil { goal.art = now.art }
        if goal != now, goal.content == now.content, goal.scene == now.scene, now.art == nil {
            // The cover arrived. It fades in beneath the title that's already there.
            if isReady(goal) { shown = goal; art = new; artFade = Fade(); swapped = true }
        } else if goal != now, fade.value < 0.02, isReady(goal) {
            shown = goal; art = goal.art == nil ? nil : goal.art == wanted.art ? new : art
            fade = Fade(); artFade = Fade(goal.art == nil ? 0 : 1); swapped = true
        }
        let isCurrent = shown == goal || (goal.content == now.content && goal.scene == now.scene && now.art == nil)
        fade.step(toward: isCurrent ? 1 : 0, passed)
        artFade.step(toward: shown?.art == nil ? 0 : 1, passed)
        settled = fade.value == 1 && (shown?.art == nil || artFade.value == 1) ? settled + passed : 0
        return swapped
    }
}

/// Takes turns between an album's covers. Spotify's cover always opens the song.
struct CoverTurns {
    private var song = "", played: TimeInterval = 0, turn = 0
    private var last: String?

    /// The cover to show now, or nil for Spotify's. `wait` is how long the last one must have been up, or nil if this is a bad moment.
    mutating func step(song new: String, others: [String], isPlaying: Bool, passed: TimeInterval, wait: TimeInterval?) -> String? {
        if new != song { song = new; played = 0; turn = 0; last = nil }
        if isPlaying { played += passed }
        if isPlaying, let wait, played >= wait, !others.isEmpty { played = 0; turn = (turn + 1) % (others.count + 1); last = turn == 0 ? nil : others[turn - 1] }
        // Hidden or switched off since then.
        if let last, !others.contains(last) { self.last = nil; turn = 0 }
        return last
    }
    /// Goes straight back to Spotify's cover.
    mutating func reset() { played = 0; turn = 0; last = nil }
}

/// Rings leave the subject on every second beat, and take about eight beats to spread.
struct RingMaker {
    static let life: TimeInterval = 5.2, gap: TimeInterval = 1.1
    private var rings: [(number: Int, born: TimeInterval)] = [], lastBeat: Int?, waiting = 0, number = 0

    mutating func step(beats: Int, time: TimeInterval) -> [MarksFrame.Ring] {
        if let lastBeat, beats > lastBeat { waiting += beats - lastBeat }
        lastBeat = beats
        rings.removeAll { time - $0.born >= Self.life || time < $0.born }
        if waiting >= 2, rings.count < 4, time - (rings.last?.born ?? -9) >= Self.gap { waiting = 0; number += 1; rings.append((number, time)) }
        return rings.map { .init(number: $0.number, age: (time - $0.born) / Self.life) }
    }
}
