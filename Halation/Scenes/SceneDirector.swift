import Foundation

/// A song's scenes, worked out in advance from when somebody sings. The position alone decides the scene,
/// so skipping anywhere lands in the right one.
struct ScenePlan: Equatable, Sendable {
    struct Step: Equatable, Sendable { var start: TimeInterval, scene: RoomScene }

    /// The dissolve takes 3 seconds, and each scene then stays for at least 3 more.
    static let fade = 3.0, hold = 3.0, early = 2.4
    /// The cover needs this long to be worth showing before the first word.
    static let opening = early + fade + hold
    static let quiet = 5.0, away = 9.0, scrap = 6.0
    static let coverFor = 30.0, collageFor = 45.0

    let steps: [Step], end: TimeInterval
    /// When singing starts almost at once, the song opens on its words, and the title waits on a paper scrap until this moment.
    let scrapUntil: TimeInterval?

    /// Without lyrics, the cover and the collage take turns.
    init(_ sheet: LyricSheet?, length: TimeInterval) {
        let end = length > 0 ? length : 3600
        self.end = end
        guard let first = sheet?.phrases.first?.start, let sheet else {
            var steps = [Step(start: 0, scene: .cover)], at = Self.coverFor
            while end - at >= Self.away {
                let isCover = steps.last!.scene == .cover
                steps.append(Step(start: at, scene: isCover ? .collage : .cover))
                at += isCover ? Self.collageFor : Self.coverFor
            }
            self.steps = steps; scrapUntil = nil
            return
        }
        var steps = [Step(start: 0, scene: .words)]
        if first >= Self.opening { steps = [Step(start: 0, scene: .cover), Step(start: first - Self.early, scene: .words)] }
        scrapUntil = first >= Self.opening ? nil : max(Self.scrap, first)
        for gap in sheet.gaps(length: end) where gap.lowerBound > 0 {
            let start = gap.lowerBound + Self.quiet, isLast = gap.upperBound >= end
            guard gap.upperBound - start > Self.away else { continue }
            steps.append(Step(start: start, scene: .collage))
            if !isLast { steps.append(Step(start: gap.upperBound - Self.early, scene: .words)) }
        }
        self.steps = steps
    }
    static let coverOnly = ScenePlan(steps: [Step(start: 0, scene: .cover)])
    private init(steps: [Step]) { self.steps = steps; end = .infinity; scrapUntil = nil }

    func scene(at t: TimeInterval) -> RoomScene { (steps.last { $0.start <= t } ?? steps[0]).scene }
    func nextChange(after t: TimeInterval) -> TimeInterval { steps.first { $0.start > t }?.start ?? .infinity }
    /// How much of the title scrap shows in the Words scene.
    func scrap(at t: TimeInterval) -> Double { scrapUntil.map { 1 - WordMotion.smooth(WordMotion.part(t, from: $0 - 0.5, over: 0.5)) } ?? 0 }

    /// How long the last cover must have been up before another may fade in now. `nil` means not now.
    /// A lyric line is never on screen while the picture changes.
    func coverWait(at t: TimeInterval, in scene: RoomScene, isAuto: Bool, sheet: LyricSheet?) -> TimeInterval? {
        guard t >= 30, end - t >= 10, !isAuto || nextChange(after: t) - t >= Self.fade + Self.hold else { return nil }
        guard scene == .words, let sheet else { return scene == .collage ? 30 : 45 }
        if let i = sheet.lastBegun(at: t), t < sheet.phrases[i].end + 0.3 { return nil }
        return sheet.nextStart(after: t) - t >= Self.fade + 0.4 ? 45 : nil
    }
}

/// Keeps a new song's picture back for a moment while its lyrics are looked up, so a song that sings at once
/// never shows its cover first and then changes its mind.
struct WordsWait {
    static let longest = 3.0
    private var content: RoomContent?, waited = 0.0

    /// Whether the new song should wait. The old one fades out as usual meanwhile.
    mutating func step(_ wanted: RoomContent, isLooking: Bool, passed: TimeInterval) -> Bool {
        if wanted != content { content = wanted; waited = 0 } else { waited += passed }
        return isLooking && waited < Self.longest
    }
}

extension LyricSheet {
    func nextStart(after t: TimeInterval) -> TimeInterval {
        let i = (lastBegun(at: t) ?? -1) + 1
        return i < phrases.count ? phrases[i].start : .infinity
    }
}
