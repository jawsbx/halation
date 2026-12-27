import Foundation

struct AlbumColors: Codable, Equatable, Sendable {
    var glow: Int           // 0xRRGGBB
    var accent: Int
    var isNeutral: Bool     // black and white art, or nearly
    var isPale = false      // mostly white or cream, where pale chalk wouldn't show
}

/// Finds the colour you'd name if someone asked. Vividness counts first, area second.
enum ColorPicker {
    /// Until a cover arrives, or when there isn't one.
    static let noCover = AlbumColors(glow: 0xDFE5F5, accent: 0xF3EAD7, isNeutral: true)

    static func pick(_ p: Pixels) -> AlbumColors {
        var colors = choose(p)
        colors.isPale = (0..<p.red.count).reduce(0) { $0 + lab(Double(p.red[$1]), Double(p.green[$1]), Double(p.blue[$1])).0 } / Double(p.red.count) > 0.78
        return colors
    }

    private static func choose(_ p: Pixels) -> AlbumColors {
        let count = 36, total = p.red.count
        struct Dot { var light, vivid, hue, weight: Double }
        var bins = [[Dot]](repeating: [], count: count), vivid = 0, paper = (a: 0.0, b: 0.0, n: 0.0), deep = [Double](repeating: 0, count: count)
        for i in 0..<total {
            let (light, a, b) = lab(Double(p.red[i]), Double(p.green[i]), Double(p.blue[i])), strength = hypot(a, b)
            if light > 0.6 { paper.a += a; paper.b += b; paper.n += 1 }
            if strength > 0.09 { vivid += 1 }
            guard strength >= 0.025 else { continue }
            let hue = (atan2(b, a) + 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
            if light > 0.1, light < 0.55 { deep[min(count - 1, Int(hue / (2 * .pi) * Double(count)))] += 1 }
            guard strength >= 0.045, light >= 0.2, light <= 0.97 else { continue }
            bins[min(count - 1, Int(hue / (2 * .pi) * Double(count)))].append(Dot(light: light, vivid: strength, hue: hue, weight: pow(strength, 2.2)))
        }
        guard Double(vivid) / Double(total) >= 0.004 else {
            // A dark cover that's one colour all over, like deep blue water, is still that colour.
            func near(_ k: Int) -> Double { deep[(k + count - 1) % count] + deep[k] + deep[(k + 1) % count] }
            let most = (0..<count).max { near($0) < near($1) }!, sum = deep.reduce(0, +)
            if near(most) > 0.4 * Double(total), near(most) > 0.75 * sum {
                let hue = (Double(most) + 0.5 + (deep[(most + 1) % count] - deep[(most + count - 1) % count]) / near(most)) / Double(count) * 2 * .pi
                return AlbumColors(glow: hex(0.62, 0.13, hue), accent: 0xF3EAD7, isNeutral: false)
            }
            // Hardly any colour. Use a soft white, tinted by the cover's own paper.
            let a = paper.a / max(1, paper.n), b = paper.b / max(1, paper.n), strength = hypot(a, b)
            return AlbumColors(glow: strength < 0.008 ? 0xDFE5F5 : hex(0.88, min(0.07, strength * 2), atan2(b, a)), accent: 0xF3EAD7, isNeutral: true)
        }
        let weights = bins.map { $0.reduce(0) { $0 + $1.weight } }
        func score(_ k: Int) -> Double { weights[(k + count - 1) % count] * 0.7 + weights[k] + weights[(k + 1) % count] * 0.7 }
        func average(_ k: Int) -> (light: Double, vivid: Double, hue: Double) {
            let near = [k - 1, k, k + 1].flatMap { bins[($0 + count) % count] }.sorted { $0.vivid > $1.vivid }
            let best = near.prefix(max(12, Int(Double(near.count) * 0.35))), sum = best.reduce(0) { $0 + $1.weight }
            func mean(_ part: (Dot) -> Double) -> Double { best.reduce(0) { $0 + part($1) * $1.weight } / sum }
            return (mean(\.light), mean(\.vivid), atan2(mean { sin($0.hue) }, mean { cos($0.hue) }))
        }
        let first = (0..<count).max { score($0) < score($1) }!, main = average(first)
        // The accent is the most vivid colour that's clearly a different one.
        let others = (0..<count).filter { min(abs($0 - first), count - abs($0 - first)) >= 5 }, second = others.max { score($0) < score($1) }!
        let hasSecond = score(second) > score(first) * 0.004 && bins[second].count > total / 1000
        let other = hasSecond ? average(second) : main
        return AlbumColors(glow: hex(min(0.8, max(0.56, main.light)), max(main.vivid, 0.15), main.hue),
                           accent: hasSecond ? hex(min(0.86, max(0.62, other.light)), max(other.vivid, 0.05), other.hue) : hex(0.84, min(main.vivid, 0.09), main.hue), isNeutral: false)
    }

    // MARK: OKLab, where distances match what the eye sees

    static func lab(_ red: Double, _ green: Double, _ blue: Double) -> (Double, Double, Double) {
        func line(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = line(red), g = line(green), b = line(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s)
    }

    /// If a colour is too vivid for the screen, it loses strength, never its hue.
    static func hex(_ light: Double, _ strength: Double, _ hue: Double) -> Int {
        var c = strength
        while true {
            let a = c * cos(hue), b = c * sin(hue)
            let l = pow(light + 0.3963377774 * a + 0.2158037573 * b, 3), m = pow(light - 0.1055613458 * a - 0.0638541728 * b, 3), s = pow(light - 0.0894841775 * a - 1.291485548 * b, 3)
            let v = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s]
            if c <= 0 || v.allSatisfy({ $0 >= -0.002 && $0 <= 1.002 }) {
                return v.reduce(0) { let x = max(0, min(1, $1)); return $0 << 8 | Int((255 * (x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055)).rounded()) }
            }
            c -= 0.004
        }
    }
}
