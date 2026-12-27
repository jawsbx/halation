import Foundation

/// One smooth song position. Spotify is read about once a second, and the Mac's own clock fills the gaps.
/// Every visual reads its time from here.
struct SongClock {
    enum Correction: Equatable { case started, ignored, eased(TimeInterval), jumped(TimeInterval) }

    static let ignoreBelow: TimeInterval = 0.030, jumpAbove: TimeInterval = 0.400, easeOver: TimeInterval = 1

    private(set) var id: String?
    private(set) var isRunning = false
    private(set) var length: TimeInterval = 0
    private var base: TimeInterval = 0, since: TimeInterval = 0
    private var fix: TimeInterval = 0          // still to be blended in, over one second from `since`

    func position(at time: TimeInterval) -> TimeInterval {
        let passed = isRunning ? max(0, time - since) : 0
        let blended = fix * min(1, passed / Self.easeOver)
        return min(max(0, base + passed + blended), length > 0 ? length : .infinity)
    }

    mutating func read(_ item: NowPlaying) -> Correction {
        let running = item.state == .playing, expected = position(at: item.readAt)
        length = item.length
        guard item.id == id, running == isRunning else {
            let isNew = item.id != id
            id = item.id; isRunning = running
            set(item.position, at: item.readAt)
            return isNew ? .started : .jumped(item.position - expected)
        }
        let error = item.position - expected
        guard running else { set(item.position, at: item.readAt); return abs(error) > Self.jumpAbove ? .jumped(error) : .ignored }
        switch abs(error) {
        case ..<Self.ignoreBelow: return .ignored
        case ...Self.jumpAbove: set(expected, at: item.readAt); fix = error; return .eased(error)
        default: set(item.position, at: item.readAt); return .jumped(error)
        }
    }

    private mutating func set(_ position: TimeInterval, at time: TimeInterval) { base = position; since = time; fix = 0 }
}
