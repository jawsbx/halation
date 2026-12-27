import Foundation

/// How words arrive.
enum LyricStyle: String, CaseIterable, Sendable { case rise = "Rise", pop = "Pop", sweep = "Sweep" }

/// How one word looks at one moment. Sizes are in design units.
struct WordLook: Equatable, Sendable {
    var opacity = 1.0, blur = 0.0, lift = 0.0, scale = 1.0
    /// White while sung, then 70%.
    var bright = 1.0
    /// How much of the word the light has crossed. `nil` outside Sweep.
    var sweep: Double?
    var glow = 0.0
}

/// One line on screen: the one being sung, or an older one on its way out.
struct LineLook: Equatable, Identifiable, Sendable {
    let id: Int
    var phrase: Phrase
    var words: [WordLook]
    /// 0 while it's being sung, 1 once it's small and above the next line.
    var up = 0.0
    /// How far the line after next has pushed it on.
    var pushed = 0.0
    var opacity = 1.0, blur = 0.0
    /// The size of the line that comes after it, which decides how high it goes.
    var nextSize = PhraseSize.normal
    var nextText = ""
    var isCurrent: Bool { up == 0 }
}

/// Works out every look from the song's position alone. Nothing is ever "started", so the same moment
/// always looks the same, and pausing or skipping needs no special care.
enum WordMotion {
    static let lead = 0.1, clears = 0.18, change = 0.5, stays = 1.5, leaves = 0.5, unsung = 0.24, oldLine = 0.42

    static func part(_ now: Double, from: Double, over: Double) -> Double { min(1, max(0, (now - from) / over)) }
    static func out(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    static func look(_ word: LyricWord, at t: TimeInterval, style: LyricStyle, isCalm: Bool) -> WordLook {
        var look = WordLook()
        switch style {
        case .rise:
            let p = out(part(t, from: word.start - 0.08, over: 0.42))
            look.opacity = p
            if !isCalm { look.blur = 10 * (1 - p); look.lift = 26 * (1 - p) }
        case .pop:
            look.opacity = part(t, from: word.start - 0.05, over: 0.11)
            let x = part(t, from: word.start - 0.05, over: 0.26)
            if !isCalm { look.scale = x < 0.6 ? 0.8 + 0.24 * out(x / 0.6) : 1.04 - 0.04 * smooth((x - 0.6) / 0.4) }
        case .sweep:
            look.sweep = part(t, from: word.start, over: max(0.1, 0.9 * (word.end - word.start)))
        }
        look.bright = 1 - 0.3 * smooth(part(t, from: word.end, over: 0.45))
        if isHeld(word) { look.glow = smooth(part(t, from: word.start, over: 0.6)) * (1 - smooth(part(t, from: word.end, over: 0.7))) }
        return look
    }

    /// Only a note that's known to be long. A glow at the wrong moment looks worse than none.
    static func isHeld(_ word: LyricWord) -> Bool { !word.isEstimated && word.endIsKnown && word.end - word.start >= 0.9 }
}

extension LyricSheet {
    /// When a line starts to leave: soon after the next one arrives, or by itself before a long gap.
    private func leaving(_ i: Int) -> TimeInterval {
        let next = i + 1 < phrases.count ? phrases[i + 1].start : .infinity, end = phrases[i].end
        return next - end >= Self.gapLength ? end + WordMotion.stays : next - WordMotion.lead + WordMotion.stays
    }

    /// When the old line starts to make room. Early enough to be clear before the first word shows, and up to 0.3 s ahead if the singer has already finished it.
    private func turning(_ i: Int) -> TimeInterval {
        guard i > 0 else { return phrases[i].start - WordMotion.clears }
        return phrases[i].start - min(0.3, max(WordMotion.clears, phrases[i].start - phrases[i - 1].end))
    }

    /// Everything to draw at one moment, oldest line first.
    func lines(at t: TimeInterval, style: LyricStyle, isCalm: Bool) -> [LineLook] {
        guard var i = lastBegun(at: t) else { return [] }
        var out: [LineLook] = []
        func rise(_ k: Int) -> Double { k < phrases.count ? WordMotion.part(t, from: turning(k), over: WordMotion.change) : 0 }
        // More than two older lines are never visible, however fast the singing is.
        for _ in 0..<4 where i >= 0 {
            defer { i -= 1 }
            let phrase = phrases[i], turn = rise(i + 1), push = rise(i + 2)
            let left = WordMotion.part(t, from: leaving(i), over: WordMotion.leaves), pushed = WordMotion.part(push, from: 0, over: 0.5)
            guard left < 1, pushed < 1 else { break }
            var line = LineLook(id: i, phrase: phrase, words: phrase.words.map { WordMotion.look($0, at: t, style: style, isCalm: isCalm) })
            let up = 1 - pow(1 - turn, 4)
            line.up = up; line.pushed = WordMotion.out(pushed)
            line.opacity = 1 - (1 - WordMotion.oldLine) * up
            line.blur = isCalm ? 0 : 2 * up
            if isCalm, turn > 0 {
                // Without movement: gone from one place, then there in the other.
                line.up = turn < 0.3 ? 0.0001 : 1; line.pushed = 0
                line.opacity = turn < 0.3 ? 1 - turn / 0.3 : WordMotion.oldLine * (turn - 0.3) / 0.7
            }
            line.opacity *= (1 - WordMotion.smooth(left)) * (1 - WordMotion.smooth(pushed))
            // The whole line shows at once in Sweep, so it fades in as the old one makes room.
            if style == .sweep { line.opacity *= WordMotion.smooth(WordMotion.part(t, from: phrase.start - WordMotion.lead, over: 0.3)) }
            if i + 1 < phrases.count { line.nextSize = phrases[i + 1].size; line.nextText = phrases[i + 1].text }
            out.append(line)
        }
        return out.reversed()
    }

    /// The title takes the space in long gaps, and leaves just before the singing starts.
    func title(at t: TimeInterval) -> Double {
        let i = lastBegun(at: t), next = (i ?? -1) + 1, start = next < phrases.count ? phrases[next].start : .infinity
        let leaving = 1 - WordMotion.smooth(WordMotion.part(t, from: start - 0.6, over: 0.5))
        guard let i else { return leaving }
        guard start - phrases[i].end >= Self.gapLength else { return 0 }
        return leaving * WordMotion.smooth(WordMotion.part(t, from: phrases[i].end + WordMotion.stays + 0.4, over: 0.6))
    }
}

extension Phrase {
    var text: String { words.enumerated().map { $1.text + ($1.joinsNext || $0 == words.count - 1 ? "" : " ") }.joined() }
}
