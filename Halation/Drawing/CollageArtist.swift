import CoreGraphics
import Foundation

struct RoomColors: Equatable, Sendable {
    var glow, accent: CGColor
    /// Dots, rings and doodles. Cream like the paper, but dark on a pale cover, where cream wouldn't show.
    var chalk = RoomColors.cream
    static let cream = color(0xF3EAD7)
    private static let dark = color(0x2A2622)
    static let ink = RoomColors(AlbumColors(glow: 0x1D1A18, accent: 0x6B6256, isNeutral: false, isPale: true))
    init(_ c: AlbumColors) {
        glow = Self.color(c.glow); accent = Self.color(c.accent)
        guard c.isPale else { return }
        chalk = Self.dark
        // Black is the second colour of a black and white cover.
        if c.isNeutral { glow = Self.dark; accent = Self.color(0x8A8377) }
    }
    static func color(_ hex: Int) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1) }
    /// Album, chalk, accent.
    subscript(_ i: Int) -> CGColor { [glow, chalk, accent][i % 3] }
}

/// Everything the chalk and dots need for one drawing. They're redrawn ten times a second.
struct MarksFrame: Equatable, Sendable {
    struct Ring: Equatable, Sendable { var number: Int, age: Double }     // age runs from 0 to 1
    var scene = RoomScene.cover
    var amount = 1.0            // 1 full, 0.5 light, 0 off
    var step = 0                // which tenth of a second
    var beat = 0.0, beatNumber = 0
    var bands = [Float](repeating: 0, count: 24)
    var rings: [Ring] = []
    var rest = 0.0
    var pan = 0.0
    /// Three drawings in the order A, B, A, C, changing five times a second.
    var drawing: Int { [0, 1, 0, 2][((step / 2) % 4 + 4) % 4] }
}

/// Draws paper and chalk with the Mac's own drawing tools. Nothing here runs on the main thread.
enum CollageArtist {
    /// Starts a picture where y runs downwards, in design units.
    static func canvas(_ width: Double, _ height: Double, _ scale: Double) -> CGContext {
        let w = max(1, Int((width * scale).rounded())), h = max(1, Int((height * scale).rounded())), c = Textures.canvas(w, h)
        prepare(c, h, scale)
        return c
    }
    static func prepare(_ c: CGContext, _ pixelsHigh: Int, _ scale: Double) {
        c.translateBy(x: 0, y: CGFloat(pixelsHigh)); c.scaleBy(x: scale, y: -scale)
    }
    static func image(_ c: CGContext, _ image: CGImage, _ r: CGRect) {
        c.saveGState(); c.interpolationQuality = .high
        c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1)
        c.draw(image, in: CGRect(origin: .zero, size: r.size)); c.restoreGState()
    }
    private static func paper(_ c: CGContext, _ area: CGRect, _ strength: Double) {
        c.saveGState(); c.setBlendMode(.multiply); c.setAlpha(strength)
        c.clip(to: area)
        c.draw(Textures.fibre, in: CGRect(x: 0, y: 0, width: 512, height: 512), byTiling: true); c.restoreGState()
    }

    // MARK: Drawn once

    /// Shadow, a strip in the album's colour, cream fibre, then the picture.
    static func print(_ layout: RoomLayout, _ picture: CGImage, _ colors: RoomColors, _ art: ArtShape) -> CGContext {
        let c = canvas(layout.width, layout.height, layout.scale), screen = CGRect(x: 0, y: 0, width: layout.width + 60, height: layout.height)
        func edge(_ out: Double, _ seed: Int?) -> CGPath {
            let p = CGMutablePath()
            for y in stride(from: -20, through: layout.height + 20, by: 3) {
                let at = CGPoint(x: layout.edge(y) - out + (seed.map { Hand.fibre(y, $0) } ?? 0), y: y)
                if p.isEmpty { p.move(to: at) } else { p.addLine(to: at) }
            }
            p.addLine(to: CGPoint(x: layout.width + 60, y: layout.height + 20)); p.addLine(to: CGPoint(x: layout.width + 60, y: -20)); p.closeSubpath()
            return p
        }
        for i in 0..<6 { c.addPath(edge(24 + Double(i) * 7, 3)); c.setFillColor(gray: 0, alpha: 0.09); c.fillPath() }
        for (out, seed, color, strength) in [(22.0, 40, colors.glow, 0.3), (11, 3, RoomColors.cream, 0.16)] {
            c.saveGState(); c.addPath(edge(out, seed)); c.clip(); c.setFillColor(color); c.fill(screen); paper(c, screen, strength); c.restoreGState()
        }
        c.addPath(edge(0, nil)); c.clip()
        image(c, picture, layout.print(art))
        return c
    }

    /// The scraps of paper behind the song title and the clock.
    static func labels(_ layout: RoomLayout, title width: Double, clockTop: Double?) -> CGContext {
        let c = canvas(layout.width, layout.height, min(layout.scale, 2))
        scrap(c, CGRect(x: 76, y: layout.labelTop, width: width, height: 82), seed: 5)
        if let clockTop { scrap(c, CGRect(x: 72, y: clockTop, width: 98, height: 48), seed: 9) }
        return c
    }
    private static func scrap(_ c: CGContext, _ r: CGRect, seed: Int) {
        let w = r.width, h = r.height
        func shape(_ out: Double) -> CGPath {
            let p = CGMutablePath()
            for s in stride(from: 0.0, to: 2 * (w + h), by: 5) {
                let f = Hand.fibre(s, seed)
                let at: CGPoint = s < w ? CGPoint(x: r.minX + s, y: r.minY - out + f * 0.8)
                    : s < w + h ? CGPoint(x: r.maxX + out + f * 1.4, y: r.minY + s - w)
                    : s < 2 * w + h ? CGPoint(x: r.maxX - (s - w - h), y: r.maxY + out + f * 0.8)
                    : CGPoint(x: r.minX - out + f * 1.4, y: r.maxY - (s - 2 * w - h))
                if p.isEmpty { p.move(to: at) } else { p.addLine(to: at) }
            }
            p.closeSubpath(); return p
        }
        c.saveGState()
        c.translateBy(x: r.midX, y: r.midY); c.rotate(by: -0.008); c.translateBy(x: -r.midX, y: -r.midY)
        for i in 0..<4 { c.saveGState(); c.translateBy(x: 0, y: 5); c.addPath(shape(2 + Double(i) * 4)); c.setFillColor(gray: 0, alpha: 0.1); c.fillPath(); c.restoreGState() }
        c.addPath(shape(0)); c.clip(); c.setFillColor(RoomColors.cream); c.fill(r.insetBy(dx: -30, dy: -30)); paper(c, r.insetBy(dx: -30, dy: -30), 0.16)
        c.restoreGState()
    }

    /// The part of the cover the outlines cover, in cover pixels. A little past its edges.
    static let outlineArea = CGRect(x: -60, y: -60, width: 1400, height: 1400)

    /// One of the three chalk drawings around the subject and its letters. `size` is units for each cover pixel.
    static func outline(_ cutout: Cutout, _ scene: RoomScene, drawing v: Int, size k: Double, scale: Double, colors: RoomColors, amount: Double) -> CGContext {
        let area = outlineArea, c = canvas(area.width * k, area.height * k, scale)
        func units(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - area.minX) * k, y: (p.y - area.minY) * k) }
        let middle = units(cutout.center), isCollage = scene == .collage
        for (i, outline) in cutout.outlines.enumerated() {
            let p = outline.map(units)
            c.setStrokeColor(RoomColors.cream); c.setAlpha(0.95)
            Hand.line(c, p, closed: true, seed: 11 + v * 50 + i * 7, width: isCollage ? 4.4 : 3.2, loose: 3.2, gaps: 0.2)
            guard amount > 0.6 else { continue }
            c.setStrokeColor(colors.glow)
            let out = isCollage ? 14.0 : 10
            Hand.line(c, p.map { let x = $0.x - middle.x, y = $0.y - middle.y, l = max(1, hypot(x, y)); return CGPoint(x: $0.x + x / l * out, y: $0.y + y / l * out) },
                      closed: true, seed: 31 + v * 50 + i * 7, width: isCollage ? 4.8 : 3.6, loose: 4, gaps: 0.38)
        }
        // A white line around every printed letter, in front of the artist.
        let letters = cutout.letters.map { $0.map(units) }
        c.saveGState(); c.setBlendMode(.clear)
        for p in letters { c.addLines(between: p); c.closePath(); c.fillPath() }
        c.restoreGState()
        c.setStrokeColor(RoomColors.cream); c.setAlpha(0.95)
        for (i, p) in letters.enumerated() { Hand.line(c, p, closed: true, seed: 51 + v * 50 + i * 7, width: 1.1 + 2.5 * k, loose: 0.6 + 1.2 * k, gaps: 0.08) }
        return c
    }

    // MARK: Drawn ten times a second, behind the subject

    static func marks(_ c: CGContext, _ layout: RoomLayout, _ f: MarksFrame, _ art: ArtShape, _ colors: RoomColors) {
        guard f.amount > 0 else { return }
        let place = layout.place(art, f.scene, pan: f.pan), v = f.drawing, tall = layout.height / 720, range = layout.range(art)
        // Dots and doodles keep off the title. With no cut-out in front of them, they keep off faces too.
        var keepOut: [CGRect] = []
        func add(_ box: CGRect, _ k: Double, _ x: Double, _ y: Double) {
            var r = CGRect(x: x + box.minX * k, y: y + box.minY * k, width: box.width * k, height: box.height * k)
            if f.scene == .collage { r.origin.y = box.minY * k - range.to; r.size.height = box.height * k + range.to - range.from }
            keepOut.append(r.insetBy(dx: -14, dy: -14))
        }
        if let title = art.titleBox { add(title, place.scale, place.x, place.y) }
        if !art.hasCutout, let face = art.face {
            if f.scene == .cover { add(face, layout.height / 1280, layout.print(art).minX, 0) } else if f.scene == .collage { add(face, layout.full, 0, 0) }
        }
        func dots(_ list: [(Double, Double, Double, Int)]) {
            for (i, (x, y, r, color)) in list.enumerated() where f.amount >= 0.6 || i % 2 == 0 {
                let at = CGPoint(x: f.scene == .collage ? x * layout.full : x + layout.extra, y: y * tall)
                if keepOut.contains(where: { $0.contains(at) }) { continue }
                let hop = i % 3 == f.beatNumber % 3 ? f.beat : 0
                c.setFillColor(colors[color])
                Hand.dot(c, at.x, at.y - hop * 6, r * (1 + hop * 0.3), seed: i * 13 + v)
            }
        }
        func doodles(star: (Double, Double, Double, Double), note: (Double, Double, Double, Double), _ seed: Int) {
            guard f.amount > 0.6 else { return }
            c.setStrokeColor(colors.chalk); c.setFillColor(colors.chalk)
            func free(_ x: Double, _ y: Double, _ r: Double) -> CGPoint? {
                let at = CGPoint(x: f.scene == .collage ? x * layout.full : x + layout.extra, y: y * tall)
                return keepOut.contains { $0.intersects(CGRect(x: at.x - r, y: at.y - 1.5 * r, width: 2 * r, height: 2 * r)) } ? nil : at
            }
            if let p = free(star.0, star.1, star.2) { Hand.star(c, p.x, p.y, star.2, seed: seed + v, width: star.3) }
            if let p = free(note.0, note.1, note.2) { Hand.note(c, p.x, p.y, note.2, seed: seed + 10 + v, width: note.3) }
        }
        switch f.scene {
        case .cover:
            // The chalk line beside the tear: cymbals at the top, bass at the bottom.
            c.setStrokeColor(RoomColors.cream)
            let line = stride(from: -24.0, through: layout.height + 24, by: 8).map { y -> CGPoint in
                let band = max(0, min(23, 23 - y / layout.height * 23)), i = Int(band), part = band - Double(i)
                let level = Double(f.bands[i]) * (1 - part) + Double(f.bands[min(23, i + 1)]) * part
                return CGPoint(x: layout.edge(y) - 52 + sin(y * 0.075 + Double(f.step) * 0.5) * level * 15 * (1 - f.rest), y: y)
            }
            Hand.line(c, line, closed: false, seed: 60 + v, width: 3, loose: 0.6)
            dots([(652, 66, 9, 1), (682, 116, 6, 2), (1212, 84, 8, 0), (1238, 612, 10, 1), (668, 640, 8, 0), (1186, 664, 6, 2)])
            doodles(star: (1200, 176, 12, 2.6), note: (690, 560, 20, 2.8), 70)
        case .collage:
            // Rings need something to spread from.
            if art.hasCutout {
                let from = CGPoint(x: art.center.x * layout.full, y: art.center.y * layout.full - f.pan)
                func soft(_ k: Double) -> Double { let k = max(0, min(1, k)); return k * k * (3 - 2 * k) }
                for ring in f.rings where ring.age > 0 && ring.age < 1 {
                    c.setStrokeColor(colors[[1, 0, 2][ring.number % 3]])
                    c.setAlpha((1 - f.rest) * soft((1 - ring.age) * 1.5) * soft(ring.age * 5))
                    Hand.ring(c, from, 150 + 630 * (1 - pow(1 - ring.age, 1.4)), seed: 300 + ring.number * 3 + v, width: f.amount > 0.6 ? 5 : 3.2)
                }
                c.setAlpha(1)
            }
            dots([(96, 300, 10, 1), (1190, 120, 11, 0), (1130, 620, 8, 2), (330, 92, 7, 0), (1226, 420, 6, 1), (150, 430, 7, 2)])
            doodles(star: (1150, 230, 15, 3), note: (196, 220, 26, 3.2), 71)
        case .words:
            c.setAlpha(0.75)
            dots([(1222, 92, 8, 1), (800, 640, 6, 0), (1236, 566, 9, 0), (1180, 44, 5, 2)])
            c.setAlpha(1)
        }
    }
}
