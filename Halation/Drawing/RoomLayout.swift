import CoreGraphics
import Foundation

enum RoomScene: String, CaseIterable, Codable, Sendable { case cover = "Cover", words = "Words", collage = "Collage" }

/// Where everything sits. The design is 1280 × 720. Taller or wider displays get extra room, never a stretched picture.
struct RoomLayout: Equatable, Sendable {
    let width, height: Double       // in design units
    let scale: Double               // pixels in one unit

    init(pixels: CGSize) {
        scale = max(0.01, min(pixels.width / 1280, pixels.height / 720))
        width = pixels.width / scale; height = pixels.height / scale
    }
    /// How much wider than the design. Art stays on the right.
    var extra: Double { width - 1280 }

    // MARK: The torn edge

    var tear: Double { 604 + extra }
    static let lean = 0.035
    func edge(_ y: Double, seed: Int = 21) -> Double {
        tear + (y - height / 2) * Self.lean + Hand.bump(seed, y / 190) * 15 + Hand.bump(seed + 1, y / 64) * 5 + Hand.bump(seed + 2, y / 27) * 1.6
    }
    /// The whole cover beside the tear. On a taller display it's larger, so the crop is shared between both sides.
    /// A printed title is never cropped at the right.
    func print(_ art: ArtShape) -> CGRect {
        let hidden = height - (width - tear), spare = art.titleBox.map { (1280 - $0.maxX) / 1280 * height - 14 } ?? .infinity
        return CGRect(x: width - height + max(0, min(spare, (hidden - 44) / 2)), y: 0, width: height, height: height)
    }
    /// Cover pixels to units when the cover fills the screen.
    var full: Double { width / 1280 }
    var clockTop: Double { 46 }
    var clockLow: Double { height - 264 }
    var labelTop: Double { height - 202 }
    /// The title keeps its distance from the middle of the screen.
    var titleTop: Double { 190 + (height - 720) / 2 }

    // MARK: The cover and its cut-out

    struct Place: Equatable, Sendable { var scale, x, y: Double }

    func place(_ art: ArtShape, _ scene: RoomScene, pan: Double) -> Place {
        // The cut-out is slightly larger than the print. Beside a title that nearly reaches the edge it grows less, so no letter leaves the screen.
        let c = art.center, room = art.titleBox.map { max(0, (1276 - $0.maxX) / max(1, $0.maxX - c.x)) }, grow = room.map { min(0.012, $0) } ?? 0.03, stays = art.hasTitle && art.edges.top
        switch scene {
        case .cover:
            let flat = height / 1280, k = flat * (1 + grow)
            return Place(scale: k, x: print(art).minX - c.x * (k - flat), y: stays ? 0 : -c.y * (k - flat))
        case .collage:
            return Place(scale: full * (1 + grow), x: -c.x * grow * full, y: -pan - (stays ? 0 : c.y * grow * full))
        case .words:
            let k = min((art.edges.right ? 470 : 430) / art.box.width, 600 / art.box.height, 0.66)
            // A subject cut off by the cover's edge stays on the screen's edge.
            return Place(scale: k, x: art.edges.right ? width + 8 - 1280 * k : 1048 + extra - art.box.midX * k,
                         y: art.edges.bottom ? height + 8 - 1280 * k : height / 2 + 6 - art.box.midY * k)
        }
    }

    // MARK: The Collage view

    /// The highest and lowest the view may go. Titled covers travel between them. Others sway.
    func range(_ art: ArtShape) -> (from: Double, to: Double, travels: Bool) {
        let end = 1280 * full - height, most = max(0, end - 60 * full)
        func hold(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(max(a, b), v)) }
        // 20% more below the box, for the chin and beard.
        let chin = art.face.map { $0.maxY + $0.height * 0.2 }
        // A face too tall for the screen loses its chin, never its eyes.
        let brow: Double = if let face = art.face { face.minY * 1.012 * full - 10 } else { .infinity }
        if art.hasTitle, let title = art.titleBox {
            let start = hold((art.box.minY - 40) * full, 0, most)
            let goal = chin.map { $0 * 1.012 * full + 50 - height } ?? min((art.outlineTop + (art.box.maxY - art.outlineTop) * 0.55) * 1.012 * full + 50 - height, title.minY * full - 16)
            return (start, hold(min(goal, brow), start, end), true)
        }
        var middle = art.hasCutout ? hold((art.box.minY - 40) * full, 0, most) + 40 : end / 2, sway = 40.0
        if let face = art.face, let chin {
            // The view can't go past the top of the cover, so a face up there leaves less room to drift.
            let low = max(0, chin * 1.03 * full + 40 - height), high = max(0, face.minY * 1.03 * full - 40)
            if low <= high { sway = min(40, (high - low) / 2); middle = hold(middle, low + sway, high - sway) } else { sway = 0; middle = min((low + high) / 2, brow) }
        }
        middle = hold(middle, sway, end - sway)
        return (middle - sway, middle + sway, false)
    }

    /// In Collage the clock moves down beside the song title when it would cover the album's title or a face.
    func clockIsLow(_ art: ArtShape) -> Bool {
        if art.hasTitle && art.box.minY < 110 { return true }
        guard let face = art.face else { return false }
        let (from, to, _) = range(art)
        return face.minX * full < 180 && face.maxX * full > 62 && face.minY * full - to < clockTop + 58 && face.maxY * full - from > clockTop - 10
    }

    /// `since` counts from when Collage appeared, so a titled cover always opens on its title.
    func pan(_ art: ArtShape, time: Double, since: Double) -> Double {
        let (from, to, travels) = range(art)
        guard travels else { return (from + to) / 2 + (to - from) / 2 * sin(time * 0.2) }
        func ease(_ k: Double) -> Double { 0.5 - 0.5 * cos(.pi * max(0, min(1, k))) }
        let q = max(0, since).truncatingRemainder(dividingBy: 25)
        return from + (to - from) * (ease((q - 1.8) / 7) - ease((q - 15) / 7))
    }
    /// When the view has reached the face, and when it leaves it again.
    static let faceReached = 8.8, faceDone = 15.0
    /// How far into that journey to start. A short Collage opens on the face, or it would end before getting there.
    static func panLead(_ art: ArtShape, left: TimeInterval) -> TimeInterval { art.showsFaceLater && left < 12 ? faceReached : 0 }
}

/// The shapes on a cover that the layout cares about, in cover pixels.
struct ArtShape: Equatable, Sendable {
    var center = CGPoint(x: 640, y: 640)
    var box = CGRect(x: 0, y: 0, width: 1280, height: 1280)     // the subject and its title together
    var outlineTop = 0.0
    var titleBox, face: CGRect?
    var edges = Cutout.Edges(top: false, right: false, bottom: false, left: false)
    var hasCutout = false
    var hasTitle: Bool { titleBox != nil }
    /// The title fills the top, so Collage starts there and only then moves down to the face.
    var showsFaceLater: Bool { hasTitle && face != nil }

    init(_ findings: CoverFindings?) {
        face = findings?.face
        if let face { center = CGPoint(x: face.midX, y: face.midY) }
        guard let cutout = findings?.cutout, let subject = Self.bounds(cutout.outlines) else { return }
        hasCutout = true
        center = cutout.center; edges = cutout.edges
        titleBox = Self.bounds(cutout.letters)
        box = titleBox.map(subject.union) ?? subject
        outlineTop = subject.minY
    }
    /// Lettering that fills the top of the screen pushes the clock down beside the song title.

    private static func bounds(_ lines: [[CGPoint]]) -> CGRect? {
        let all = lines.flatMap(\.self)
        guard let x0 = all.map(\.x).min(), let x1 = all.map(\.x).max(), let y0 = all.map(\.y).min(), let y1 = all.map(\.y).max(), x1 > x0, y1 > y0 else { return nil }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}
