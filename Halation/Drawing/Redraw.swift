import Foundation

/// Decides what has moved far enough to be worth drawing again. Everything is measured against what was last drawn, so slow changes still add up.
enum Redraw {
    /// How far round the screen the light has moved, in design units.
    private static func moved(_ a: LightLook, _ b: LightLook, lap: Float) -> Float {
        if a.isStill && b.isStill { return 0 }      // an even line has no head
        let head = abs(a.head - b.head)
        return max(min(head, 1 - head), abs(a.reach - b.reach)) * lap
    }
    private static func lap(_ shape: Float) -> Float { 2 * 720 * (shape + 1) }

    /// A blurred layer. The softer it is, the further the light can move before it shows. Colour and strength are added later.
    static func soft(_ old: LightLook?, _ new: LightLook, shape: Float, blur: Float) -> Bool {
        guard let old, old.isStill == new.isStill, old.trail == new.trail, (old.reach >= 1) == (new.reach >= 1) else { return true }
        return moved(old, new, lap: lap(shape)) > blur / 14 || abs(old.beat - new.beat) > 0.05
    }

    /// The whole light. A move of just over half a pixel, or a change of about one step of brightness.
    static func light(_ old: LightLook?, _ new: LightLook, width: Double, height: Double) -> Bool {
        guard let old, old.isStill == new.isStill, old.trail == new.trail else { return true }
        let a = old.color, b = new.color
        return moved(old, new, lap: lap(Float(width / height))) > Float(0.6 * 720 / height) || abs(old.beat - new.beat) > 0.008
            || max(abs(old.strength - new.strength), abs(old.spill - new.spill), abs(a.red - b.red), abs(a.green - b.green), abs(a.blue - b.blue)) > 0.003
    }

    /// The words being sung. Slow endings change by less than anyone can see for many frames, but the very last step is always drawn, so words settle sharp.
    static func words(_ old: [LineLook], _ new: [LineLook]) -> Bool {
        func shows(_ a: Double, _ b: Double, _ step: Double) -> Bool { a != b && (abs(a - b) > step || b == 0 || b == 1) }
        guard old.count == new.count else { return true }
        return zip(old, new).contains { a, b in
            a.id != b.id || a.phrase != b.phrase || a.nextSize != b.nextSize || a.nextText != b.nextText || a.words.count != b.words.count
                || shows(a.up, b.up, 0.001) || shows(a.pushed, b.pushed, 0.002) || shows(a.opacity, b.opacity, 0.004) || shows(a.blur, b.blur, 0.05)
                || zip(a.words, b.words).contains { a, b in
                    (a.sweep == nil) != (b.sweep == nil) || shows(a.sweep ?? 0, b.sweep ?? 0, 0.0004) || shows(a.opacity, b.opacity, 0.004) || shows(a.blur, b.blur, 0.05)
                        || shows(a.lift, b.lift, 0.1) || shows(a.scale, b.scale, 0.0005) || shows(a.bright, b.bright, 0.004) || shows(a.glow, b.glow, 0.004)
                }
        }
    }

    /// How long the last room may stay up. A slow drift looks the same at 30 a second. Fades, pans and beats need 60.
    static func roomWait(_ old: RoomFrame?, _ new: RoomFrame) -> TimeInterval {
        let fast = 1 / 70.0, slow = 1 / 35.0
        guard let old, old.layout == new.layout, old.scene == new.scene, old.shape == new.shape, old.picture == new.picture, old.cut == new.cut, old.label == new.label,
              old.base.count == new.base.count, zip(old.base, new.base).allSatisfy({ $0.soft == $1.soft && abs($0.weight - $1.weight) < 0.002 }) else { return fast }
        let fades = max(abs(old.shown - new.shown), abs(old.scrap - new.scrap), abs(old.art - new.art), abs(old.rest - new.rest))
        // A beat lifts the picture by two units.
        return fades > 0.002 || abs(old.pan - new.pan) + 2 * abs(old.beat - new.beat) > 0.2 ? fast : slow
    }
}
