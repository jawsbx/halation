import Accelerate
import CoreGraphics
import simd
import Foundation

/// Finds a title printed over or above the artist, and separates its letters from the picture.
enum Lettering {
    struct Found: Sendable { var text: String; var box: CGRect }    // box in cover pixels, from the top left
    private static let labels = ["ADVIS", "EXPLIC", "PARENT", "CONTENT", "DVISOR", "ADVISU", "EXPUC", "PLLENT"]

    /// Only lettering that's big, and covers the subject or sits right above it.
    static func pick(_ found: [Found], subject: Mask) -> [CGRect] {
        let side = subject.side, whole = CGRect(x: 0, y: 0, width: side, height: side)
        return found.compactMap { item in
            let text = item.text.uppercased(), box = item.box.intersection(whole).integral
            guard item.box.height >= 0.045 * Double(side), item.box.height < 0.45 * Double(side), box.width > 4, !labels.contains(where: text.contains) else { return nil }
            let x = Int(box.minX)..<min(side, Int(box.maxX)), y = Int(box.minY)..<min(side, Int(box.maxY))
            let covered = y.reduce(0) { sum, j in sum + x.count { subject.on[j * side + $0] } }
            let under = y.upperBound..<min(side, y.upperBound + Int(0.35 * Double(side)))
            let below = x.count { i in under.contains { subject.on[$0 * side + i] } }
            return Double(covered) / Double(x.count * y.count) > 0.02 || Double(below) / Double(x.count) > 0.25 ? box : nil
        }
    }

    /// Just the letters inside a box, or nothing when they can't be told apart from what's behind them.
    static func letters(_ p: Pixels, in box: CGRect) -> Plane? {
        let side = p.side, h = Int(box.height), pad = Int(Double(h) * 0.22)
        let x0 = max(0, Int(box.minX) - pad), x1 = min(side, Int(box.maxX) + pad), y0 = max(0, Int(box.minY) - pad), y1 = min(side, Int(box.maxY) + pad)
        let w = x1 - x0, t = y1 - y0, n = w * t
        guard w > 12, t > 12 else { return nil }
        let soft = [p.red, p.green, p.blue].map { Plane(side, values: $0).blurred(1) }
        var colors = [SIMD3<Float>](repeating: .zero, count: n), inside = [Bool](repeating: false, count: n), frame = inside
        for y in 0..<t { for x in 0..<w {
            let i = (y + y0) * side + x + x0, k = y * w + x
            colors[k] = cielab(soft[0].values[i], soft[1].values[i], soft[2].values[i])
            inside[k] = CGFloat(x + x0) >= box.minX && CGFloat(x + x0) < box.maxX && CGFloat(y + y0) >= box.minY && CGFloat(y + y0) < box.maxY
            frame[k] = (y < 4 && y0 > 0) || (y >= t - 4 && y1 < side) || (x < 4 && x0 > 0) || (x >= w - 4 && x1 < side)
        } }
        // The letters' colour fills the box but is rare around it.
        let middles = groups(colors, 6)
        var nearest = [Int](repeating: 0, count: n), away = [Float](repeating: 0, count: n)
        for k in 0..<n { var best = Float.infinity; for (i, m) in middles.enumerated() { let d = simd_distance(colors[k], m); if d < best { best = d; nearest[k] = i; away[k] = d } } }
        let insideCount = inside.count { $0 }, frameCount = frame.count { $0 }
        var chosen: (score: Double, group: Int)?
        for g in middles.indices {
            var inner = 0, outer = 0, rim = 0
            for k in 0..<n where nearest[k] == g && away[k] < 26 { if inside[k] { inner += 1 } else { outer += 1 }; if frame[k] { rim += 1 } }
            let fill = Double(inner) / Double(max(1, insideCount))
            guard fill >= 0.04, fill <= 0.6 else { continue }
            let around = max(Double(outer) / Double(max(1, n - insideCount)), Double(rim) / Double(max(1, frameCount))), score = (around + 0.004) / fill
            if score < chosen?.score ?? .infinity { chosen = (score, g) }
        }
        guard let chosen, chosen.score <= 0.45 else { return nil }
        let members = (0..<n).filter { nearest[$0] == chosen.group && inside[$0] }.map { colors[$0] }
        let color = SIMD3<Float>(middle(members.map(\.x)), middle(members.map(\.y)), middle(members.map(\.z)))
        var strength = colors.map { max(0, min(1, (44 - simd_distance($0, color)) / 16)) }

        // Keep whole letters. Drop specks, and pieces that are mostly outside the box.
        let size = max(w, t)
        var mask = Mask(size)
        for y in 0..<t { for x in 0..<w { mask.on[y * size + x] = strength[y * w + x] > 0.5 } }
        let (names, pieces) = mask.pieces()
        var kept = [Int](repeating: 0, count: pieces.count + 1)
        for y in 0..<t { for x in 0..<w where inside[y * w + x] { kept[Int(names[y * size + x])] += 1 } }
        let good = Set(pieces.filter { Double($0.area) > 0.0035 * Double(h * h) && Double(kept[Int($0.label)]) / Double($0.area) > 0.35 }.map(\.label))
        // Real lettering is several tall pieces spread across its box. One star or a shiny patch isn't.
        let tall = pieces.filter { good.contains($0.label) && Double($0.box.y1 - $0.box.y0) > 0.4 * Double(h) }
        guard tall.count >= 2 || tall.contains(where: { Double($0.box.x1 - $0.box.x0) > 2.2 * Double(h) }),
              let from = tall.map(\.box.x0).min(), let to = tall.map(\.box.x1).max(), Double(to - from) > 0.6 * box.width, box.width > 1.3 * box.height else { return nil }
        // Every letter, or none. A gap wider than a letter means some were missed.
        var filled = [Bool](repeating: false, count: w)
        for piece in tall { for x in piece.box.x0...min(w - 1, piece.box.x1) { filled[x] = true } }
        let left = Int(box.minX) - x0, right = min(w, Int(box.maxX) - x0)
        var gap = 0, widest = 0, covered = 0
        for x in left..<right { if filled[x] { covered += 1; gap = 0 } else { gap += 1; widest = max(widest, gap) } }
        guard Double(covered) > 0.55 * box.width, Double(widest) < 0.75 * Double(h) else { return nil }
        // Letters don't run along the edge of their own box. A background does.
        var rim = 0, onRim = 0
        for y in 0..<t { for x in 0..<w where (x < 3 && x0 > 0) || (x >= w - 3 && x1 < side) || (y < 3 && y0 > 0) || (y >= t - 3 && y1 < side) { rim += 1; if good.contains(names[y * size + x]) { onRim += 1 } } }
        guard Double(onRim) < 0.06 * Double(max(1, rim)) else { return nil }
        var area = 0, edge = 0
        for y in 0..<t { for x in 0..<w {
            var near = false
            for v in max(0, y - 1)...min(t - 1, y + 1) { for u in max(0, x - 1)...min(w - 1, x + 1) where good.contains(names[v * size + u]) { near = true } }
            if !near { strength[y * w + x] = 0; continue }
            guard good.contains(names[y * size + x]) else { continue }
            area += 1
            if x == 0 || y == 0 || x == w - 1 || y == t - 1 || !mask.on[y * size + x - 1] || !mask.on[y * size + x + 1] || !mask.on[(y - 1) * size + x] || !mask.on[(y + 1) * size + x] { edge += 1 }
        } }
        // Hairline strokes disappear under a white line, so they're left on the print.
        guard edge > 0, 2 * Double(area) / Double(edge) > 9 else { return nil }
        var out = Plane(side)
        for y in 0..<t { for x in 0..<w { out.values[(y + y0) * side + x + x0] = strength[y * w + x] } }
        return out
    }

    private static func middle(_ v: [Float]) -> Float { v.isEmpty ? 0 : v.sorted()[v.count / 2] }

    private static func cielab(_ red: Float, _ green: Float, _ blue: Float) -> SIMD3<Float> {
        func line(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
        func f(_ v: Float) -> Float { v > 0.008856 ? cbrtf(v) : 7.787 * v + 16 / 116 }
        let r = line(red), g = line(green), b = line(blue)
        let x = f((0.412453 * r + 0.357580 * g + 0.180423 * b) / 0.950456), y = f(0.212671 * r + 0.715160 * g + 0.072169 * b), z = f((0.019334 * r + 0.119193 * g + 0.950227 * b) / 1.088754)
        return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
    }

    /// Splits colours into groups. The same picture always gives the same groups.
    private static func groups(_ all: [SIMD3<Float>], _ count: Int) -> [SIMD3<Float>] {
        let step = max(1, all.count / 9000), sample = stride(from: 0, to: all.count, by: step).map { all[$0] }
        var best: (spread: Float, middles: [SIMD3<Float>]) = (.infinity, []), roll: UInt32 = 1
        for _ in 0..<4 {
            roll &+= 7
            var middles = [sample[Int(Bumps.value(roll) * Float(sample.count - 1))]]
            var near = sample.map { simd_distance_squared($0, middles[0]) }
            while middles.count < count {
                roll &+= 1
                var left = Bumps.value(roll) * vDSP.sum(near), pick = 0
                for (i, d) in near.enumerated() { left -= d; if left <= 0 { pick = i; break } }
                middles.append(sample[pick])
                for i in sample.indices { near[i] = min(near[i], simd_distance_squared(sample[i], sample[pick])) }
            }
            var spread: Float = 0
            for _ in 0..<24 {
                var sums = [SIMD3<Float>](repeating: .zero, count: count), counts = [Float](repeating: 0, count: count)
                spread = 0
                for c in sample {
                    var d = Float.infinity, g = 0
                    for i in 0..<count { let e = simd_distance_squared(c, middles[i]); if e < d { d = e; g = i } }
                    sums[g] += c; counts[g] += 1; spread += d
                }
                for i in 0..<count where counts[i] > 0 { middles[i] = sums[i] / counts[i] }
            }
            if spread < best.spread { best = (spread, middles) }
        }
        return best.middles
    }
}
