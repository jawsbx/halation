import CoreGraphics
import simd
import Foundation

/// The cover's subject, ready to draw. All places are in cover pixels, 1280 across.
struct Cutout: Codable, Equatable, Sendable {
    struct Edges: Codable, Equatable, Sendable { var top, right, bottom, left: Bool }
    var outlines: [[CGPoint]]       // for the chalk line
    var letters: [[CGPoint]]        // one outline for each printed letter. Empty when the title is clear of the artist
    var center: CGPoint
    var edges: Edges                // the cover's edges it runs off
}

enum CutoutMaker {
    /// Notches narrower than this are filled. About 7% of the cover.
    static let notch = 91
    enum Reject: String, Error { case nothingFound, tooSmall, tooBig, inPieces, ragged, blendsIn }

    /// Fills notches and holes, drops specks, then decides whether what's left is one clear subject.
    static func clean(_ found: Plane, notch: Int = notch) throws(Reject) -> Mask {
        let raw = Mask(found)
        guard raw.on.contains(true) else { throw .nothingFound }
        let closed = raw.closed(notch), (labels, pieces) = closed.pieces(), big = pieces.filter { $0.area > 6000 }.sorted { $0.area > $1.area }
        guard let first = big.first else { throw .tooSmall }
        let keep = Set(big.map(\.label))
        var mask = Mask(closed.side)
        for i in labels.indices { mask.on[i] = keep.contains(labels[i]) }
        mask = mask.holesFilled()
        let share = mask.share, all = big.reduce(0) { $0 + $1.area }
        if share < 0.04 { throw .tooSmall }
        if share > 0.80 { throw .tooBig }
        if big.count > 4 || Double(first.area) / Double(all) < 0.66 { throw .inPieces }
        // A clear shape's edge is short for its size. Torn bits have long, wandering edges.
        let (again, list) = mask.pieces()
        for piece in list where piece.area > 40000 {
            let edge = Double(mask.edge(of: piece, again).count)
            if edge * edge / Double(piece.area) > 95 { throw .ragged }
        }
        return mask
    }

    /// Drops pieces you can't really see the edge of, like a black shape on black. Cutting those out looks like a mistake.
    static func visible(_ mask: Mask, _ p: Pixels) throws(Reject) -> Mask {
        let side = mask.side, (labels, pieces) = mask.pieces(), soft = p.blurred(4)
        var drop = Set<Int32>(), kept = 0
        for piece in pieces {
            let share = clearShare(mask.edge(of: piece, labels), soft)
            if share < 0.37 { drop.insert(piece.label) } else { kept += piece.area }
        }
        guard Double(kept) > 0.04 * Double(side * side) else { throw .blendsIn }
        guard !drop.isEmpty else { return mask }
        var out = mask
        for i in labels.indices where drop.contains(labels[i]) { out.on[i] = false }
        return out
    }

    /// How much of an outline has a clear change of colour across it, from 0 to 1.
    static func clearShare(_ edge: [CGPoint], _ soft: Pixels) -> Double {
        let side = soft.side, n = edge.count, step = 12
        func color(_ x: Double, _ y: Double) -> (Double, Double, Double)? {
            guard x >= 0, y >= 0, x < Double(side), y < Double(side) else { return nil }
            let i = Int(y) * side + Int(x)
            return ColorPicker.lab(Double(soft.red[i]), Double(soft.green[i]), Double(soft.blue[i]))
        }
        var clear = 0, all = 0
        for i in stride(from: 0, to: n, by: step) {
            let a = edge[(i + n - 14) % n], b = edge[(i + 14) % n], dx = b.x - a.x, dy = b.y - a.y, l = hypot(dx, dy)
            guard l > 1, let one = color(edge[i].x + dy / l * 15, edge[i].y - dx / l * 15), let two = color(edge[i].x - dy / l * 15, edge[i].y + dx / l * 15) else { continue }
            all += 1
            let d = one.0 - two.0, e = one.1 - two.1, f = one.2 - two.2
            if (d * d + e * e + f * f).squareRoot() > 0.09 { clear += 1 }
        }
        return all == 0 ? 1 : Double(clear) / Double(all)
    }

    /// Puts the subject on cream paper with a soft shadow, and its title on top with a thinner rim.
    static func make(_ p: Pixels, found: Plane, mask: Mask, letters: Plane?) -> (cutout: Cutout, image: CGImage?) {
        let side = p.side, n = side * side
        var hard = Plane(side)
        let inner = mask.shrunk(2)
        for i in 0..<n { hard.values[i] = inner.on[i] ? 1 : 0 }
        hard = hard.blurred(1.2)
        var a = Plane(side)
        for i in 0..<n { a.values[i] = max(mask.on[i] ? found.values[i] : 0, hard.values[i]) }
        a = a.blurred(1)
        let solid = Mask(a, above: 0.4999), away = solid.distance()
        let wide = Bumps.plane(3, 70, side: side), fine = Bumps.plane(4, 9, side: side), fibre = Bumps.plane(5, 3, side: side)
        var rim = Plane(side)
        for i in 0..<n { rim.values[i] = max(a.values[i], max(0, min(1, (8 + 10 * (wide.values[i] - 0.5) + 6 * (fine.values[i] - 0.5) - away.values[i]) / 1.6))) }
        let shadow = rim.shifted(8, 10).blurred(15)
        var out = p, alpha = [Float](repeating: 0, count: n)
        let cream: SIMD3<Float> = [243 / 255, 234 / 255, 215 / 255]
        for i in 0..<n {
            let r = rim.values[i], s = shadow.values[i] * 0.55, al = r + s * (1 - r)
            alpha[i] = al
            guard al > 0.001 else { out.red[i] = 0; out.green[i] = 0; out.blue[i] = 0; continue }
            let paper = cream * (0.90 + 0.16 * fibre.values[i]) * r, m = a.values[i]
            let c = (paper * (1 - m) + SIMD3(p.red[i], p.green[i], p.blue[i]) * m) / al
            out.red[i] = c.x; out.green[i] = c.y; out.blue[i] = c.z
        }
        var letterLines: [[CGPoint]] = [], whole = solid
        if let letters {
            let ink = Mask(letters, above: 0.4999), gap = ink.distance(), wide = Bumps.plane(6, 60, side: side), fine = Bumps.plane(7, 9, side: side)
            var rim = Plane(side)
            for i in 0..<n { rim.values[i] = max(letters.values[i], max(0, min(1, (7 + 5 * (wide.values[i] - 0.5) + 3.2 * (fine.values[i] - 0.5) - gap.values[i]) / 1.6))) }
            let shadow = rim.shifted(5, 7).blurred(9)
            // White letters would melt into a cream rim. Theirs is dark, so the white line outside it still shows.
            var light = 0.0, count = 0.0
            for i in stride(from: 0, to: n, by: 7) where ink.on[i] { light += ColorPicker.lab(Double(p.red[i]), Double(p.green[i]), Double(p.blue[i])).0; count += 1 }
            let edge: SIMD3<Float> = light / max(1, count) > 0.85 ? [29 / 255, 26 / 255, 24 / 255] : cream
            for i in 0..<n {
                let s = shadow.values[i] * 0.5, r = rim.values[i], t = letters.values[i]
                guard s > 0.001 || r > 0 else { continue }
                let paper = edge * (0.90 + 0.16 * fibre.values[i]) * (1 - t) + SIMD3(p.red[i], p.green[i], p.blue[i]) * t
                let c = SIMD3(out.red[i], out.green[i], out.blue[i]) * (1 - s * 0.8) * (1 - r) + paper * r
                out.red[i] = c.x; out.green[i] = c.y; out.blue[i] = c.z
                alpha[i] = max(alpha[i], s, r)
                if ink.on[i] { whole.on[i] = true }
            }
            letterLines = lines(gap.map { $0 < 9 ? 1 : 0 }.blurred(3), least: 500, most: 12, every: 11, points: 14)
        }
        let around = lines(away.map { $0 < 11 ? 1 : 0 }.blurred(9), least: 9000, most: 2, every: 17, points: 40)
        var x = 0.0, y = 0.0, count = 0.0
        for j in 0..<side { for i in 0..<side where solid.on[j * side + i] { x += Double(i); y += Double(j); count += 1 } }
        func touches(_ on: (Int) -> Int) -> Bool { Double((0..<side).count { whole.on[on($0)] }) / Double(side) > 0.04 }
        let edges = Cutout.Edges(top: touches { 2 * side + $0 }, right: touches { $0 * side + side - 3 }, bottom: touches { (side - 3) * side + $0 }, left: touches { $0 * side + 2 })
        return (Cutout(outlines: around, letters: letterLines, center: CGPoint(x: (x / max(1, count)).rounded(), y: (y / max(1, count)).rounded()), edges: edges), out.image(alpha: alpha))
    }

    /// Outlines of the largest pieces, with evenly spaced points.
    private static func lines(_ plane: Plane, least: Int, most: Int, every: Int, points: Int) -> [[CGPoint]] {
        let mask = Mask(plane), (labels, pieces) = mask.pieces()
        return pieces.filter { $0.area >= least }.sorted { $0.area > $1.area }.prefix(most).map { piece in
            let edge = mask.edge(of: piece, labels), count = max(points, edge.count / every)
            return (0..<count).map { edge[min(edge.count - 1, $0 * edge.count / count)] }
        }
    }
}

extension Mask {
    /// Loses `width` pixels all round, but not where it meets the cover's edge.
    func shrunk(_ width: Int) -> Mask {
        var outside = self
        for i in on.indices { outside.on[i] = !on[i] }
        let away = outside.distance()
        var out = Mask(side)
        for i in on.indices { out.on[i] = away.values[i] > Float(width) }
        return out
    }
}
