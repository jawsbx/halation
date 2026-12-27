import CoreGraphics
import Foundation

/// Draws the way a hand does: curves that wander, and lines whose pressure changes. A new seed draws it again.
enum Hand {
    static func roll(_ n: Int) -> Double { Double(Bumps.value(UInt32(truncatingIfNeeded: n))) }

    /// Smooth random movement from -1 to 1.
    static func bump(_ seed: Int, _ x: Double) -> Double {
        let i = Int(x.rounded(.down)), f = x - Double(i), u = f * f * (3 - 2 * f)
        let a = roll(seed * 7919 + i), b = roll(seed * 7919 + i + 1)
        return (a + (b - a) * u) * 2 - 1
    }

    /// `loose` is how far it wanders, `gaps` how often it breaks.
    static func line(_ c: CGContext, _ p: [CGPoint], closed: Bool, seed: Int, width: Double, loose: Double, gaps: Double = 0) {
        let n = p.count
        guard n > 2 else { return }
        c.setLineCap(.round); c.setLineJoin(.round)
        let around = closed ? max(3, Int((Double(n) * 0.3).rounded())) : 0
        func wander(_ s: Int, _ i: Int) -> Double {
            guard closed else { return bump(s, Double(i) * 0.3) }
            // Ends where it began, so a closed line has no jump.
            let x = Double((i + n) % n) / Double(n) * Double(around), k = Int(x), f = x - Double(k), u = f * f * (3 - 2 * f)
            let a = roll(s * 7919 + k), b = roll(s * 7919 + (k + 1) % around)
            return (a + (b - a) * u) * 2 - 1
        }
        func at(_ i: Int) -> CGPoint { let a = p[(i + n) % n]; return CGPoint(x: a.x + wander(seed, i) * loose, y: a.y + wander(seed + 1, i) * loose) }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        for i in closed ? 0..<n : 1..<(n - 1) {
            if gaps > 0, bump(seed + 9, Double(i) * 0.13) > 1 - gaps { continue }
            let q = at(i)
            c.setLineWidth(width * (1 + wander(seed + 6, i) * 0.34))
            c.move(to: middle(at(i - 1), q))
            c.addQuadCurve(to: middle(q, at(i + 1)), control: q)
            c.strokePath()
        }
    }

    static func dot(_ c: CGContext, _ x: Double, _ y: Double, _ r: Double, seed: Int) {
        let p = (0..<9).map { i -> CGPoint in
            let a = Double(i) / 9 * 2 * .pi, q = r * (1 + bump(seed, Double(i) * 0.9) * 0.2)
            return CGPoint(x: x + cos(a) * q, y: y + sin(a) * q * 0.92)
        }
        func middle(_ i: Int) -> CGPoint { let a = p[i % 9], b = p[(i + 1) % 9]; return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        c.move(to: middle(8))
        for i in 0..<9 { c.addQuadCurve(to: middle(i), control: p[i]) }
        c.closePath(); c.fillPath()
    }

    static func ring(_ c: CGContext, _ at: CGPoint, _ r: Double, seed: Int, width: Double) {
        let n = max(40, Int(r / 9))
        line(c, (0..<n).map { let a = Double($0) / Double(n) * 2 * .pi; return CGPoint(x: at.x + cos(a) * r, y: at.y + sin(a) * r) }, closed: true, seed: seed, width: width, loose: 2 + r * 0.007, gaps: 0.1)
    }

    static func star(_ c: CGContext, _ x: Double, _ y: Double, _ r: Double, seed: Int, width: Double) {
        for i in 0..<3 {
            let a = Double(i) * 1.047 + bump(seed, Double(i)) * 0.12, q = r * (i > 0 ? 0.8 : 1)
            line(c, [-1.3, -1, -0.4, 0.4, 1, 1.3].map { CGPoint(x: x + cos(a) * q * $0, y: y + sin(a) * q * $0) }, closed: false, seed: seed + i * 7, width: width, loose: 1)
        }
    }

    static func note(_ c: CGContext, _ x: Double, _ y: Double, _ r: Double, seed: Int, width: Double) {
        dot(c, x, y, r * 0.42, seed: seed)
        func path(_ p: [(Double, Double)], _ seed: Int) { line(c, p.map { CGPoint(x: x + r * $0.0, y: y + r * $0.1) }, closed: false, seed: seed, width: width, loose: 0.8) }
        path([(0.36, 4 / r), (0.38, 0), (0.42, -0.7), (0.44, -1.3), (0.45, -1.45)], seed)
        path([(0.42, -1.4), (0.45, -1.36), (0.8, -1.1), (0.95, -0.7), (0.96, -0.6)], seed + 3)
    }

    /// The fine fibre along a torn edge.
    static func fibre(_ s: Double, _ seed: Int) -> Double { bump(seed + 7, s / 41) * 3.2 + bump(seed + 8, s / 17) * 1.2 + bump(seed + 5, s / 5) * 0.5 }
}

/// Paper fibre, film grain and rubbed-out chalk. Made once, then repeated across the screen.
enum Textures {
    static let fibre: CGImage = {
        let n = 512, c = canvas(n, n)
        speckle(c, n) { 128 + (Hand.roll($0) - 0.5) * 46 }
        c.setLineWidth(1)
        for i in 0..<1500 {
            let x = Hand.roll(i * 5 + 1) * 512, y = Hand.roll(i * 5 + 2) * 512, a = Hand.roll(i * 5 + 3) * 6.3, l = 5 + Hand.roll(i * 5 + 4) * 20
            c.setStrokeColor(gray: Hand.roll(i * 5 + 5) > 0.5 ? 1 : 0, alpha: 0.2)
            c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l)); c.strokePath()
        }
        return c.makeImage()!
    }()
    static let grain: [CGImage] = (0..<4).map { s in let c = canvas(320, 320); speckle(c, 320) { Hand.roll($0 + s * 200003) * 255 }; return c.makeImage()! }
    /// Where the chalk has rubbed away. Only its transparency matters.
    static let rubbed: CGImage = {
        let c = canvas(768, 768)
        c.scaleBy(x: 2, y: 2)
        for i in 0..<9500 {
            c.setFillColor(gray: 0, alpha: 0.2 + Hand.roll(i + 9) * 0.55)
            let r = 0.4 + Hand.roll(i * 3 + 77) * 1.1
            c.fillEllipse(in: CGRect(x: Hand.roll(i * 3 + 78) * 384 - r, y: Hand.roll(i * 3 + 79) * 384 - r, width: 2 * r, height: 2 * r))
        }
        return c.makeImage()!
    }()

    static func canvas(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    private static func speckle(_ c: CGContext, _ n: Int, _ value: (Int) -> Double) {
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<n * n { let v = UInt8(max(0, min(255, value(i)))); bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = 255 }
    }
}
