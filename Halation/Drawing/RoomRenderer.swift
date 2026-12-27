import CoreGraphics
import Metal
import simd
import Synchronization

/// A picture on the graphics chip. Safe to hand between threads once it's made.
struct Picture: @unchecked Sendable, Equatable {
    let texture: MTLTexture
    static func == (a: Picture, b: Picture) -> Bool { a.texture === b.texture }
}

/// Everything the drawing needs for one frame of the room.
struct RoomFrame: Equatable {
    struct Base: Equatable { var soft: Picture, weight: Double }
    var layout: RoomLayout
    var scene = RoomScene.cover
    var shape = ArtShape(nil)
    var base: [Base] = []                   // the blurred covers. Their weights add up to 1, or less over black
    var picture, back, cut, front, label: Picture?
    var shown = 0.0                         // the dissolve
    var scrap = 0.0                         // the title's paper in the Words scene
    var art = 1.0                           // lets a late cover fade in under its title
    var rest = 0.0
    var time = 0.0, pan = 0.0, beat = 0.0
    var step = 0, drawing = 0
}

/// Draws the room into any texture: blurred cover, torn print, marks, cut-out, paper, then the light on top.
final class RoomRenderer: @unchecked Sendable {
    private struct Room {
        var size, place, drift, rubBack, rubFront, grain: SIMD2<Float>
        var cut, full, pan, scene, shown, art, rest, cutAlpha, hasCut, label: Float
    }
    private struct Base { var size, corner: SIMD2<Float>; var side, weight: Float }

    let light: LightRenderer
    var device: MTLDevice { light.device }
    private let queue, roomQueue: MTLCommandQueue, base, room: MTLRenderPipelineState, shows: [MTLPixelFormat: MTLRenderPipelineState]
    private var blurred: MTLTexture?
    /// Three rooms in turn, so one that may still be going to the display is never drawn over. `ready` is the newest finished one.
    private struct Pages { var ready: Int?, isDrawing = false, finished = 0 }
    private var pages: [MTLTexture] = []
    private final class Turn: Sendable { let now = Mutex(Pages()) }
    private let turn = Turn()
    private let fibre, rubbed, empty: Picture, grain: [Picture]

    init() throws {
        light = try LightRenderer()
        let device = light.device
        guard let queue = device.makeCommandQueue(), let roomQueue = device.makeCommandQueue() else { throw LightRenderer.Failure.noGraphics }
        self.queue = queue; self.roomQueue = roomQueue
        let library = try device.makeLibrary(source: RoomShader.source, options: nil)
        func pipeline(_ name: String, _ format: MTLPixelFormat, adds: Bool = false) throws -> MTLRenderPipelineState {
            let about = MTLRenderPipelineDescriptor()
            about.vertexFunction = library.makeFunction(name: "fill"); about.fragmentFunction = library.makeFunction(name: name)
            let color = about.colorAttachments[0]!
            color.pixelFormat = format
            if adds { color.isBlendingEnabled = true; color.sourceRGBBlendFactor = .one; color.destinationRGBBlendFactor = .one }
            return try device.makeRenderPipelineState(descriptor: about)
        }
        base = try pipeline("base", .rgba16Float, adds: true)
        room = try pipeline("room", .bgra8Unorm)
        shows = [.bgra8Unorm: try pipeline("show", .bgra8Unorm), .rgba16Float: try pipeline("show", .rgba16Float)]
        func fixed(_ image: CGImage) throws -> Picture { guard let p = Self.picture(image, device, queue) else { throw LightRenderer.Failure.noGraphics }; return p }
        fibre = try fixed(Textures.fibre); rubbed = try fixed(Textures.rubbed); grain = try Textures.grain.map(fixed)
        empty = try fixed(Textures.canvas(1, 1).makeImage()!)
    }

    /// The picture moves slowly, and covers are only so sharp, so the room is drawn at up to 1.7 pixels a unit. Light and words are always at full detail.
    static func roomSize(_ display: CGSize) -> CGSize {
        let k = min(1, 1.7 / RoomLayout(pixels: display).scale)
        return CGSize(width: (display.width * k).rounded(), height: (display.height * k).rounded())
    }

    /// The last room isn't finished yet, so there's no point in starting another.
    var isDrawingRoom: Bool { turn.now.withLock { $0.isDrawing } }
    /// Goes up with every finished room, so the screen can tell there's a new one to show.
    var finishedRooms: Int { turn.now.withLock { $0.finished } }

    /// `f` may be nil when only the light has moved. The last room is used again.
    /// The room takes longer than one frame of a 120 Hz display, so on screen it's drawn alongside and shown when it's done. The light never waits for it.
    /// `waits` puts this exact room in the picture, for tests.
    func draw(_ f: RoomFrame?, _ look: LightLook?, into target: MTLTexture, corner: Float = 10, boost: Float = 1, waits: Bool = true, onRoom: (@Sendable (Double) -> Void)? = nil, finish: (MTLCommandBuffer) -> Void = { _ in }) {
        if let f { startRoom(f, waits: waits, onRoom) }
        guard let i = turn.now.withLock({ $0.ready }), let work = queue.makeCommandBuffer(), let show = shows[target.pixelFormat] else { return }
        let kept = pages[i], room = { (e: MTLRenderCommandEncoder) in
            e.setRenderPipelineState(show); e.setFragmentTexture(kept, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if let look { light.draw(look, into: target, corner: corner, boost: boost, over: true, work: work, under: room) } else { pass(target, work, clear: false, room) }
        finish(work)
        work.commit()
    }

    /// Starts a room without showing anything yet.
    func startRoom(_ f: RoomFrame, waits: Bool, _ onRoom: (@Sendable (Double) -> Void)?) {
        guard !isDrawingRoom, let work = roomQueue.makeCommandBuffer() else { return }
        let w = Int((f.layout.width * f.layout.scale).rounded()), h = Int((f.layout.height * f.layout.scale).rounded())
        if pages.first?.width != w || pages.first?.height != h {
            let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            about.usage = [.renderTarget, .shaderRead]; about.storageMode = .private
            pages = (0..<3).compactMap { _ in device.makeTexture(descriptor: about) }
            turn.now.withLock { $0.ready = nil }
        }
        guard pages.count == 3 else { return }
        let isFirst = turn.now.withLock { $0.ready == nil }, page = turn.now.withLock { t in t.isDrawing = true; return ((t.ready ?? 2) + 1) % 3 }
        draw(f, into: pages[page], work)
        work.addCompletedHandler { [turn] done in
            turn.now.withLock { $0 = Pages(ready: page, finished: $0.finished + 1) }
            onRoom?(done.gpuEndTime - done.gpuStartTime)
        }
        work.commit()
        if waits || isFirst { work.waitUntilCompleted(); turn.now.withLock { $0.ready = page; $0.isDrawing = false } }
    }

    private func draw(_ f: RoomFrame, into kept: MTLTexture, _ work: MTLCommandBuffer) {
        let size = SIMD2(Float(f.layout.width), Float(f.layout.height))
        if blurred == nil || blurred!.width != Int(f.layout.width / 4) || blurred!.height != Int(f.layout.height / 4) {
            let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Int(f.layout.width / 4), height: Int(f.layout.height / 4), mipmapped: false)
            about.usage = [.renderTarget, .shaderRead]; about.storageMode = .private
            blurred = device.makeTexture(descriptor: about)
        }
        guard let blurred else { return }
        pass(blurred, work, clear: true) { e in
            e.setRenderPipelineState(base)
            let wide = max(f.layout.width / 1280, f.layout.height / 1230)
            for item in f.base where item.weight > 0.003 {
                var b = Base(size: size, corner: [Float(-60 * wide), Float((-170 - 60 * sin(f.time * 0.11)) * wide)], side: Float(1400 * wide), weight: Float(item.weight))
                e.setFragmentTexture(item.soft.texture, index: 0)
                e.setFragmentBytes(&b, length: MemoryLayout<Base>.stride, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        let place = f.layout.place(f.shape, f.scene, pan: f.pan), calm = f.shape.hasTitle && f.scene != .words ? 0.25 : 1
        func rub(_ d: Int) -> SIMD2<Float> { [Float((d * 37) % 90 - 90), Float((d * 53) % 90 - 90)] }
        var about = Room(size: size, place: [Float(place.x), Float(place.y)], drift: [Float(sin(f.time * 0.31) * 4 * calm), Float((cos(f.time * 0.23) * 3 - f.beat * 2) * calm)],
                        rubBack: rub(f.step), rubFront: rub(f.drawing * 3), grain: [Float(Int(Hand.roll(f.step) * 300)), Float(Int(Hand.roll(f.step + 9) * 300))],
                        cut: Float(place.scale), full: Float(f.layout.full), pan: Float(f.pan), scene: f.scene == .cover ? 0 : f.scene == .words ? 1 : 2,
                        shown: Float(f.shown), art: f.picture == nil && f.scene != .words ? 0 : Float(f.art), rest: Float(f.rest), cutAlpha: f.scene == .words ? 0.66 : 1, hasCut: f.cut == nil ? 0 : 1, label: f.label == nil ? 0 : f.scene == .collage ? 1 : Float(f.scrap))
        pass(kept, work, clear: false) { e in
            e.setRenderPipelineState(room)
            e.setFragmentBytes(&about, length: MemoryLayout<Room>.stride, index: 0)
            let layers = [blurred] + [f.picture, f.back, f.cut, f.front, f.label, fibre, grain[((f.step % 4) + 4) % 4], rubbed].map { ($0 ?? empty).texture }
            for (i, t) in layers.enumerated() { e.setFragmentTexture(t, index: i) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    private func pass(_ target: MTLTexture, _ work: MTLCommandBuffer, clear: Bool, _ draw: (MTLRenderCommandEncoder) -> Void) {
        let about = MTLRenderPassDescriptor()
        about.colorAttachments[0].texture = target
        about.colorAttachments[0].loadAction = clear ? .clear : .dontCare
        about.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        about.colorAttachments[0].storeAction = .store
        guard let e = work.makeRenderCommandEncoder(descriptor: about) else { return }
        draw(e); e.endEncoding()
    }

    // MARK: Pictures

    func picture(_ image: CGImage) -> Picture? { Self.picture(image, device, queue) }
    func picture(_ canvas: CGContext) -> Picture? { Self.picture(canvas, device, queue, smaller: false) }

    private static func picture(_ image: CGImage, _ device: MTLDevice, _ queue: MTLCommandQueue) -> Picture? {
        let c = Textures.canvas(image.width, image.height)
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return picture(c, device, queue, smaller: image.width > 600)
    }
    /// `smaller` also makes reduced copies, so a large picture stays smooth when it's drawn small.
    private static func picture(_ c: CGContext, _ device: MTLDevice, _ queue: MTLCommandQueue, smaller: Bool) -> Picture? {
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: c.width, height: c.height, mipmapped: smaller)
        about.usage = .shaderRead; about.storageMode = .shared
        guard let data = c.data, let texture = device.makeTexture(descriptor: about) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, c.width, c.height), mipmapLevel: 0, withBytes: data, bytesPerRow: c.bytesPerRow)
        if smaller, let work = queue.makeCommandBuffer(), let e = work.makeBlitCommandEncoder() { e.generateMipmaps(for: texture); e.endEncoding(); work.commit(); work.waitUntilCompleted() }
        return Picture(texture: texture)
    }
}

/// Three canvases that the chalk is drawn into in turn, so the graphics chip never reads one that's being drawn.
final class MarksCanvas: @unchecked Sendable {
    private let pages: [(context: CGContext, picture: Picture)]
    private var next = 0
    let layout: RoomLayout

    init?(_ device: MTLDevice, _ layout: RoomLayout) {
        // Chalk is soft, so it doesn't need every pixel of a very sharp display.
        let scale = min(layout.scale, 1.6), w = Int((layout.width * scale).rounded()), h = Int((layout.height * scale).rounded())
        let align = device.minimumLinearTextureAlignment(for: .rgba8Unorm), row = (w * 4 + align - 1) / align * align
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        about.usage = .shaderRead; about.storageMode = .shared
        pages = (0..<3).compactMap { _ in
            guard let buffer = device.makeBuffer(length: row * h, options: .storageModeShared), let texture = buffer.makeTexture(descriptor: about, offset: 0, bytesPerRow: row),
                  let c = CGContext(data: buffer.contents(), width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            CollageArtist.prepare(c, h, scale)
            return (c, Picture(texture: texture))
        }
        self.layout = layout
        if pages.count < 3 { return nil }
    }

    /// Call from one background queue only.
    func draw(_ f: MarksFrame, _ art: ArtShape, _ colors: RoomColors) -> Picture {
        let page = pages[next]
        next = (next + 1) % pages.count
        page.context.saveGState()
        page.context.clear(CGRect(x: 0, y: 0, width: layout.width + 1, height: layout.height + 1))
        CollageArtist.marks(page.context, layout, f, art, colors)
        page.context.restoreGState()
        return page.picture
    }
}
