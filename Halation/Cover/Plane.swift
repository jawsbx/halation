import Accelerate
import CoreGraphics

/// A square picture of numbers, one per pixel. All cover work happens at 1280 × 1280.
struct Plane: Sendable {
    static let size = 1280
    let side: Int
    var values: [Float]

    init(_ side: Int = Plane.size, fill: Float = 0) { self.side = side; values = [Float](repeating: fill, count: side * side) }
    init(_ side: Int = Plane.size, values: [Float]) { self.side = side; self.values = values }

    func map(_ change: (Float) -> Float) -> Plane { Plane(side, values: values.map(change)) }

    /// A soft Gaussian blur. Edges carry on outwards.
    func blurred(_ sigma: Float) -> Plane {
        let half = max(1, Int((sigma * 3).rounded(.up)))
        var kernel = (-half...half).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
        kernel = vDSP.divide(kernel, vDSP.sum(kernel))
        var from = values, to = Plane(side)
        let row = side * 4, n = vImagePixelCount(side)
        from.withUnsafeMutableBytes { f in to.values.withUnsafeMutableBytes { t in
            var a = vImage_Buffer(data: f.baseAddress, height: n, width: n, rowBytes: row), b = vImage_Buffer(data: t.baseAddress, height: n, width: n, rowBytes: row)
            vImageSepConvolve_PlanarF(&a, &b, nil, 0, 0, kernel, UInt32(kernel.count), kernel, UInt32(kernel.count), 0, 0, vImage_Flags(kvImageEdgeExtend))
        } }
        return to
    }

    /// Moved right and down, with nothing coming in behind it.
    func shifted(_ x: Int, _ y: Int) -> Plane {
        var out = Plane(side)
        for j in y..<side { for i in x..<side { out.values[j * side + i] = values[(j - y) * side + i - x] } }
        return out
    }
}

/// Yes or no for each pixel.
struct Mask: Sendable {
    let side: Int
    var on: [Bool]

    init(_ side: Int = Plane.size) { self.side = side; on = [Bool](repeating: false, count: side * side) }
    init(_ plane: Plane, above limit: Float = 0.5) { side = plane.side; on = plane.values.map { $0 > limit } }
    var share: Double { Double(on.count { $0 }) / Double(on.count) }

    /// How far each pixel is from the nearest one that's on. Exact, in pixels.
    func distance() -> Plane {
        let n = side, far: Float = 1e12
        var d = on.map { $0 ? 0 : far }
        // One pass down the columns, then a lower envelope of parabolas along each row (Felzenszwalb's method).
        d.withUnsafeMutableBufferPointer { d in
            for x in 0..<n {
                var run: Float = 1e6
                for y in 0..<n { run = d[y * n + x] == 0 ? 0 : run + 1; d[y * n + x] = run }
                run = 1e6
                for y in stride(from: n - 1, through: 0, by: -1) { run = d[y * n + x] == 0 ? 0 : min(run + 1, d[y * n + x]); d[y * n + x] = run }
            }
            var row = [Float](repeating: 0, count: n), place = [Int](repeating: 0, count: n), edge = [Float](repeating: 0, count: n + 1)
            for y in 0..<n {
                for x in 0..<n { row[x] = min(1e10, d[y * n + x] * d[y * n + x]) }
                var k = 0
                place[0] = 0; edge[0] = -.infinity; edge[1] = .infinity
                for q in 1..<n {
                    func meet(_ p: Int) -> Float { ((row[q] + Float(q * q)) - (row[p] + Float(p * p))) / Float(2 * (q - p)) }
                    var s = meet(place[k])
                    while k > 0, s <= edge[k] { k -= 1; s = meet(place[k]) }
                    k += 1
                    place[k] = q; edge[k] = s; edge[k + 1] = .infinity
                }
                k = 0
                for q in 0..<n {
                    while edge[k + 1] < Float(q) { k += 1 }
                    let away = Float(q - place[k])
                    d[y * n + q] = (away * away + row[place[k]]).squareRoot()
                }
            }
        }
        return Plane(side, values: d)
    }

    /// Fills holes and notches narrower than `width`, without growing the shape. The cover's edge counts as solid where the shape touches it.
    func closed(_ width: Int) -> Mask {
        let pad = width / 2 + 16, n = side + pad * 2, reach = Float(width) / 2
        var big = Mask(n)
        for y in 0..<n { let from = min(side - 1, max(0, y - pad)); for x in 0..<n { big.on[y * n + x] = on[from * side + min(side - 1, max(0, x - pad))] } }
        let near = big.distance()
        var outside = Mask(n)
        for i in outside.on.indices { outside.on[i] = near.values[i] > reach }
        let back = outside.distance()
        var result = Mask(side)
        for y in 0..<side { for x in 0..<side { result.on[y * side + x] = back.values[(y + pad) * n + x + pad] > reach } }
        return result
    }

    struct Piece { var label: Int32, area: Int, start: Int, box: (x0: Int, y0: Int, x1: Int, y1: Int) }

    /// Each separate piece, touching at corners included.
    func pieces() -> (labels: [Int32], list: [Piece]) {
        var labels = [Int32](repeating: 0, count: on.count), list: [Piece] = [], queue: [Int] = []
        for start in on.indices where on[start] && labels[start] == 0 {
            let label = Int32(list.count + 1)
            var piece = Piece(label: label, area: 0, start: start, box: (side, side, 0, 0))
            queue.removeAll(keepingCapacity: true); queue.append(start); labels[start] = label
            var next = 0
            while next < queue.count {
                let i = queue[next], x = i % side, y = i / side
                next += 1; piece.area += 1
                piece.box = (min(piece.box.x0, x), min(piece.box.y0, y), max(piece.box.x1, x), max(piece.box.y1, y))
                for v in max(0, y - 1)...min(side - 1, y + 1) { for u in max(0, x - 1)...min(side - 1, x + 1) {
                    let j = v * side + u
                    if on[j], labels[j] == 0 { labels[j] = label; queue.append(j) }
                } }
            }
            list.append(piece)
        }
        return (labels, list)
    }

    /// Everything not reachable from outside.
    func holesFilled() -> Mask {
        let n = side + 2
        var reached = [Bool](repeating: false, count: n * n), queue = [0]
        reached[0] = true
        var next = 0
        while next < queue.count {
            let i = queue[next], x = i % n, y = i / n
            next += 1
            for (u, v) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where u >= 0 && v >= 0 && u < n && v < n {
                let j = v * n + u
                if reached[j] || (u > 0 && v > 0 && u <= side && v <= side && on[(v - 1) * side + u - 1]) { continue }
                reached[j] = true; queue.append(j)
            }
        }
        var out = Mask(side)
        for y in 0..<side { for x in 0..<side { out.on[y * side + x] = !reached[(y + 1) * n + x + 1] } }
        return out
    }

    /// The outer edge of one piece, pixel by pixel, clockwise.
    func edge(of piece: Piece, _ labels: [Int32]) -> [CGPoint] {
        let around = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
        func has(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < side && y < side && labels[y * side + x] == piece.label }
        let start = (x: piece.start % side, y: piece.start / side)
        var at = start, from = 6, points = [CGPoint(x: at.x, y: at.y)], first: Int?
        for _ in 0..<side * 40 {
            var turned: Int?
            for k in 0..<8 { let way = (from + k) % 8; if has(at.x + around[way].0, at.y + around[way].1) { turned = way; break } }
            guard let way = turned else { break }
            if at == start { if first == nil { first = way } else if way == first { break } }
            at = (at.x + around[way].0, at.y + around[way].1)
            points.append(CGPoint(x: at.x, y: at.y))
            from = (way + 5) % 8
        }
        if points.count > 1 { points.removeLast() }
        return points
    }
}

/// Smooth random bumps from 0 to 1, about `cell` pixels wide. The same seed always gives the same bumps.
enum Bumps {
    static func plane(_ seed: UInt32, _ cell: Int, side: Int = Plane.size) -> Plane {
        var out = Plane(side)
        let across = side / cell + 5
        let grid = (0..<across * across).map { value(UInt32($0) &+ seed &* 7919) }
        func weights(_ f: Float) -> SIMD4<Float> { [((-0.5 * f + 1) * f - 0.5) * f, (1.5 * f - 2.5) * f * f + 1, ((-1.5 * f + 2) * f + 0.5) * f, (0.5 * f - 0.5) * f * f] }
        let columns = (0..<side).map { x -> (Int, SIMD4<Float>) in let p = Float(x) / Float(cell); return (Int(p), weights(p - p.rounded(.down))) }
        for y in 0..<side {
            let (j, wy) = columns[y]
            let line = (0..<across).map { i in (0..<4).reduce(Float(0)) { $0 + grid[(j + $1) * across + i] * wy[$1] } }
            for x in 0..<side { let (i, wx) = columns[x]; out.values[y * side + x] = line[i] * wx[0] + line[i + 1] * wx[1] + line[i + 2] * wx[2] + line[i + 3] * wx[3] }
        }
        return out
    }
    /// 0 to 1 from any whole number.
    static func value(_ n: UInt32) -> Float {
        var x = (n ^ 0x9E3779B9) &* 0x85EBCA6B
        x ^= x >> 13; x = x &* 0xC2B2AE35; x ^= x >> 16
        return Float(x) / 4294967296
    }
}
