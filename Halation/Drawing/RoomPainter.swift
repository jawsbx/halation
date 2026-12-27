import CoreText
import Foundation
import Synchronization

/// Everything that's drawn once for a picture on screen: the torn print, the cut-out, its outlines and the paper scraps.
final class Stage: Sendable {
    struct Key: Hashable, Sendable {
        var art: String?, isStudied = false, scene = RoomScene.cover
        var width = 0, height = 0           // pixels
        var amount = 1.0, glow = 0, accent = 0, isNeutral = false, isPale = false
        var labelWidth = 0.0
    }
    let key: Key, layout: RoomLayout, shape: ArtShape, colors: RoomColors
    let picture, cut, label: Picture?
    let front: [Picture]

    init(_ key: Key, _ art: CoverArt?, _ renderer: RoomRenderer) {
        self.key = key
        let layout = RoomLayout(pixels: CGSize(width: key.width, height: key.height))
        let shape = ArtShape(art?.findings), isPaper = art?.isPaper == true
        // Chalk in a pale colour would vanish on cream paper, so it's drawn in ink.
        let colors: RoomColors = isPaper ? .ink : RoomColors(AlbumColors(glow: key.glow, accent: key.accent, isNeutral: key.isNeutral, isPale: key.isPale))
        self.layout = layout; self.shape = shape; self.colors = colors
        picture = switch key.scene {
        case .cover: art.flatMap { renderer.picture(CollageArtist.print(layout, $0.picture, colors, shape)) }
        case .collage: art.flatMap { renderer.picture($0.picture) }
        case .words: nil
        }
        cut = art?.cutout.flatMap(renderer.picture)
        if let cutout = art?.findings?.cutout, key.amount > 0 {
            let size = layout.place(shape, key.scene, pan: 0).scale
            front = (0..<3).compactMap { renderer.picture(CollageArtist.outline(cutout, key.scene, drawing: $0, size: size, scale: min(layout.scale, 1.6), colors: colors, amount: key.amount)) }
        } else { front = [] }
        // In Words, only the title gets a scrap, and only when singing starts at once.
        let clockTop = key.scene == .words ? nil : layout.clockIsLow(shape) ? layout.clockLow : layout.clockTop
        label = key.labelWidth > 0 && (key.scene == .words || (key.scene == .collage && !isPaper)) ? renderer.picture(CollageArtist.labels(layout, title: key.labelWidth, clockTop: clockTop)) : nil
    }
}

/// Prepares stages and redraws the chalk, all away from the main thread.
@MainActor final class RoomPainter {
    private let renderer: RoomRenderer
    private let slow = DispatchQueue(label: "halation.stages", qos: .userInitiated), quick = DispatchQueue(label: "halation.marks", qos: .userInteractive)
    private var ready: [Stage] = [], making = Set<Stage.Key>()

    init(_ renderer: RoomRenderer) { self.renderer = renderer }

    /// The finished stage, or nil while it's being drawn. Asking again is free.
    func stage(_ key: Stage.Key, _ art: CoverArt?) -> Stage? {
        if let i = ready.firstIndex(where: { $0.key == key }) {
            if i > 0 { ready.insert(ready.remove(at: i), at: 0) }
            return ready[0]
        }
        guard making.isEmpty || !making.contains(key) else { return nil }
        making.insert(key)
        slow.async { [renderer, weak self] in
            let stage = Stage(key, art, renderer)
            Task { @MainActor in
                guard let self else { return }
                self.making.remove(key)
                self.ready.insert(stage, at: 0)
                if self.ready.count > 4 { self.ready.removeLast() }
            }
        }
        return nil
    }

    // MARK: Chalk

    private struct Drawn { var picture: Picture?, stage: Stage.Key?, isBusy = false }
    private let drawn = Mutex(Drawn())
    private final class Canvas: @unchecked Sendable { var marks: MarksCanvas? }     // only used on the quick queue
    private let canvas = Canvas()
    private var asked: (Stage.Key, MarksFrame)?

    /// The latest chalk for this stage. Draws the next one when something has changed.
    func marks(_ frame: MarksFrame, on stage: Stage) -> Picture? {
        let isNew = asked == nil || asked!.0 != stage.key || asked!.1.step != frame.step || asked!.1.amount != frame.amount || (asked!.1.rest != frame.rest && frame.rest == 1)
        if isNew, drawn.withLock({ let isFree = !$0.isBusy; $0.isBusy = true; return isFree }) {
            asked = (stage.key, frame)
            quick.async { [canvas, renderer, weak self] in
                if canvas.marks?.layout != stage.layout { canvas.marks = MarksCanvas(renderer.device, stage.layout) }
                let picture = canvas.marks?.draw(frame, stage.shape, stage.colors)
                self?.finish(picture, stage.key)
            }
        }
        return drawn.withLock { $0.stage == stage.key ? $0.picture : nil }
    }
    private nonisolated func finish(_ picture: Picture?, _ key: Stage.Key) { drawn.withLock { $0 = Drawn(picture: picture, stage: key, isBusy: false) } }

    /// How wide the paper scrap must be to hold a title and artist, each on one line.
    static func labelWidth(_ title: String, _ artist: String) -> Double {
        func width(_ text: String, _ size: CGFloat, _ weight: CGFloat) -> Double {
            guard let font = Figtree.ctFont(size, weight: weight) else { return 0 }
            return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])), nil, nil, nil)
        }
        return (40 + min(560, max(60, width(title, 30, 800), width(artist, 21, 500)))).rounded(.up)
    }
}
