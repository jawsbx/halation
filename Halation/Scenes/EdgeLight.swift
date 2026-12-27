import Foundation

enum LightMode: String, CaseIterable, Sendable { case lap = "Lap", drift = "Drift", still = "Still" }

/// A colour in ordinary sRGB, 0 to 1.
struct LightColor: Equatable, Sendable {
    var red, green, blue: Float
    init(_ hex: Int) { red = Float(hex >> 16 & 255) / 255; green = Float(hex >> 8 & 255) / 255; blue = Float(hex & 255) / 255 }
    /// Cool white, until a cover's colour is known.
    static let unknown = LightColor(0xDFE5F5)
    static let nothingPlaying = LightColor(0x4C6CD1)

    func eased(toward goal: LightColor, by part: Double) -> LightColor {
        var out = self
        let p = Float(part)
        out.red += (goal.red - red) * p; out.green += (goal.green - green) * p; out.blue += (goal.blue - blue) * p
        return max(abs(goal.red - out.red), abs(goal.green - out.green), abs(goal.blue - out.blue)) < 0.003 ? goal : out
    }
}

/// Everything the drawing needs for one frame. Head and reach are shares of a lap, from top centre, clockwise.
struct LightLook: Equatable, Sendable {
    var head: Float = 0
    var reach: Float = 0        // how far behind the head anything is lit
    var trail: Float = 1        // 1 marks the part you've heard
    var isStill = false         // an even line all the way round
    var beat: Float = 0
    var strength: Float = 0     // fades and resting
    var spill: Float = 1        // the soft layers only
    var color = LightColor.unknown
}

/// Decides where the light is and how bright. It never draws, so it can be tested with made-up times.
struct EdgeLight {
    struct Input {
        enum What: Equatable { case nothing, song(id: String) }
        var what = What.nothing
        var position: TimeInterval = 0, length: TimeInterval = 0
        var isPlaying = false       // false while paused, and during adverts, so the light rests
        var beat: Float = 0, mode = LightMode.lap
        var color: LightColor?      // nil until the cover's colour is known
        var reducesMotion = false
    }

    static let slideTime: TimeInterval = 0.4, restingStrength = 0.55, fadeSpeed = 4.0

    /// What the light is currently showing. During a song change that's still the old song.
    private struct Shown: Equatable { var what: Input.What, lap: Int, mode: LightMode }
    private var shown: Shown?
    private var tint = LightColor.unknown
    private var lap = 0
    private var fade = 0.0, fadeRate = 0.0
    private var rest = 1.0, restStep = 1.0
    private var progress = 0.0, wasCurrent = false
    private var last: (what: Input.What, position: TimeInterval)?
    private var slide: (head: Double, reach: Double, turn: Double, time: TimeInterval)?
    private var drift = 0.0

    mutating func step(_ input: Input, passed: TimeInterval) -> LightLook {
        let target = input.length > 0 ? min(1, max(0, input.position / input.length)) : 0
        noticeRepeat(input)

        // A song with no known length can't make a lap, so the light drifts.
        let mode: LightMode = input.what == .nothing ? .still : input.mode == .lap && input.length <= 0 ? .drift : input.mode
        let wanted = Shown(what: input.what, lap: lap, mode: mode)
        if shown == nil { shown = wanted; tint = input.color ?? .unknown; wasCurrent = false; progress = target }
        if shown != wanted, fade < 0.02 { shown = wanted; tint = input.color ?? .unknown; fade = 0; fadeRate = 0; slide = nil; progress = target; wasCurrent = true }
        let isCurrent = shown == wanted
        // A colour that arrives during its own song blends in. The light never blinks for it.
        if isCurrent, let color = input.color { tint = tint.eased(toward: color, by: 1 - exp(-passed * 3.5)) }
        spring(toward: isCurrent ? 1 : 0, passed)

        let restSpeed = 1 - exp(-passed * 6), isResting = !input.isPlaying && input.what != .nothing
        restStep += ((isResting ? 1 : 0) - restStep) * restSpeed
        rest += (restStep - rest) * restSpeed
        if abs(rest - (isResting ? 1 : 0)) < 0.0005 { rest = isResting ? 1 : 0; restStep = rest }

        // While a song fades out, its light stays where it was.
        if isCurrent {
            let expected = progress + (input.isPlaying && input.length > 0 ? passed / input.length : 0)
            if !wasCurrent || abs(target - expected) * input.length > 0.75 { startSlide(to: target) }
            progress = target
        }
        wasCurrent = isCurrent
        drift = (drift + passed * 0.09 * (1 - rest)).truncatingRemainder(dividingBy: 1)

        var look = LightLook(), head = progress, reach = progress
        if var move = slide {
            move.time += passed
            let part = min(1, move.time / Self.slideTime), eased = part * part * (3 - 2 * part)
            // The start of the trail travels too, so crossing the top never flashes.
            head = progress - move.turn * (1 - eased)
            reach = move.reach + (progress - move.reach) * eased
            slide = part < 1 ? move : nil
        }
        let showing = shown?.mode ?? .still
        if showing == .drift { head = drift; reach = 1 }
        look.head = Float(head - head.rounded(.down))
        if head == 1 { look.head = 1 }
        look.reach = Float(reach)
        look.trail = showing == .lap ? 1 : 0
        look.isStill = showing == .still
        look.beat = input.reducesMotion ? 0 : input.beat * Float(1 - rest)
        let isEmpty = shown?.what == .nothing
        look.strength = Float(fade * (isEmpty ? 0.45 : 1 - (1 - Self.restingStrength) * rest))
        look.spill = isEmpty ? 0.6 : 1
        look.color = tint
        return look
    }

    /// The same song starting again from its end is a new lap, not a skip.
    private mutating func noticeRepeat(_ input: Input) {
        if let last, last.what == input.what, input.length > 10, last.position > input.length - 3, input.position < 3 { lap += 1 }
        last = (input.what, input.position)
    }

    /// Takes the shorter way round.
    private mutating func startSlide(to target: Double) {
        var turn = target - progress
        turn -= turn.rounded()
        // A half-lap jump could go either way. Going forward looks right.
        if turn == -0.5 { turn = 0.5 }
        slide = (progress, progress, turn, 0)
    }

    private mutating func spring(toward goal: Double, _ passed: TimeInterval) {
        let steps = max(1, Int((passed / 0.01).rounded(.up))), h = passed / Double(steps), w = Self.fadeSpeed
        for _ in 0..<min(steps, 200) { fadeRate += (w * w * (goal - fade) - 2 * w * fadeRate) * h; fade += fadeRate * h }
        fade = min(1, max(0, fade))
        if abs(goal - fade) < 0.0005, abs(fadeRate) < 0.005 { fade = goal; fadeRate = 0 }
    }
}
