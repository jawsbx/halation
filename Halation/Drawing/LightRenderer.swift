import Metal
import simd

/// Draws one frame of the edge light into any texture. The soft layers are blurred at a quarter and half of 720p, so they cost very little.
final class LightRenderer: @unchecked Sendable {
    /// Matches `Look` in the drawing code.
    private struct Look {
        var size: SIMD2<Float>, head, reach, trail, still, beat, strength, spill, boost: Float
        var color: SIMD4<Float>
        var inset: Float = 5, corner, topCorner, pixel: Float
    }
    private struct Soft { let unit: Float, blur: Float; var textures: [MTLTexture] = [], drawn: LightLook? }
    enum Failure: Error { case noGraphics }
    /// The widest, softest light ends before this many units from the edge, so nothing further in needs drawing.
    static let reach = 180.0

    let device: MTLDevice
    private let queue: MTLCommandQueue, layer, blur: MTLRenderPipelineState
    private let finals: [MTLPixelFormat: MTLRenderPipelineState]
    private var spill = Soft(unit: 4, blur: 34), bleed = Soft(unit: 2, blur: 7), aspect: Float = 0
    private let softTail = LightTail.soft, coreTail = LightTail.core

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw Failure.noGraphics }
        self.device = device; self.queue = queue
        let library = try device.makeLibrary(source: LightShader.source, options: nil)
        func pipeline(_ name: String, _ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let about = MTLRenderPipelineDescriptor()
            about.vertexFunction = library.makeFunction(name: "cover")
            about.fragmentFunction = library.makeFunction(name: name)
            about.colorAttachments[0].pixelFormat = format
            // The light goes on top of whatever is already there.
            if name == "light" {
                about.colorAttachments[0].isBlendingEnabled = true
                about.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha; about.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: about)
        }
        layer = try pipeline("layer", .r16Float)
        blur = try pipeline("blur", .r16Float)
        finals = [.bgra8Unorm: try pipeline("light", .bgra8Unorm), .rgba16Float: try pipeline("light", .rgba16Float)]
    }

    /// The light alone, on an empty picture. `finish` runs before the frame is sent.
    func draw(_ look: LightLook, into target: MTLTexture, corner: Float = 10, finish: (MTLCommandBuffer) -> Void = { _ in }) {
        guard let work = queue.makeCommandBuffer() else { return }
        draw(look, into: target, corner: corner, boost: 1, over: false, work: work)
        finish(work)
        work.commit()
    }

    /// `under` draws first, in the same pass, because every pass costs time on the processor.
    /// `boost` above 1 is only for displays that can go brighter than normal white.
    func draw(_ look: LightLook, into target: MTLTexture, corner: Float, boost: Float, over: Bool, whole: Bool = false, work: MTLCommandBuffer, under: ((MTLRenderCommandEncoder) -> Void)? = nil) {
        let shape = Float(target.width) / Float(target.height)
        if shape != aspect { aspect = shape; spill.textures = small(spill.unit); bleed.textures = small(bleed.unit); spill.drawn = nil; bleed.drawn = nil }
        guard let final = finals[target.pixelFormat] else { return }
        var values = Look(size: [720 * shape, 720], head: look.head, reach: look.reach, trail: look.trail, still: look.isStill ? 1 : 0, beat: look.beat,
                          strength: look.strength, spill: look.spill, boost: boost, color: [look.color.red, look.color.green, look.color.blue, 1], corner: corner, topCorner: corner, pixel: 720 / Float(target.height))
        // Widths on a beat, then the trail's width and strength. From the motion spec.
        // The blurred layers are kept until the light has moved enough to show in them.
        if Redraw.soft(spill.drawn, look, shape: shape, blur: spill.blur) { spill.drawn = look; soften(spill, [60 + 50 * look.beat, 46, 0.30, spill.unit], &values, work) }
        if Redraw.soft(bleed.drawn, look, shape: shape, blur: bleed.blur) { bleed.drawn = look; soften(bleed, [14 + 10 * look.beat, 10, 0.38, bleed.unit], &values, work) }
        pass(final, target, work, keep: over, only: whole || !over ? nil : Self.border(target.width, target.height), under: under) {
            $0.setFragmentTexture(self.spill.textures[0], index: 0)
            $0.setFragmentTexture(self.bleed.textures[0], index: 1)
            $0.setFragmentBytes(&values, length: MemoryLayout<Look>.stride, index: 0)
            $0.setFragmentBytes(self.coreTail, length: self.coreTail.count * 4, index: 1)
        }
    }

    private func soften(_ soft: Soft, _ widths: SIMD4<Float>, _ values: inout Look, _ work: MTLCommandBuffer) {
        var widths = widths
        let table = softTail, a = soft.textures[0], b = soft.textures[1]
        withUnsafePointer(to: &values) { values in
            pass(layer, a, work) {
                $0.setFragmentBytes(values, length: MemoryLayout<Look>.stride, index: 0)
                $0.setFragmentBytes(table, length: table.count * 4, index: 1)
                $0.setFragmentBytes(&widths, length: 16, index: 2)
            }
        }
        for (from, to, way) in [(a, b, SIMD2<Float>(1 / Float(a.width), 0)), (b, a, SIMD2<Float>(0, 1 / Float(a.height)))] {
            var way = SIMD3<Float>(way, soft.blur / soft.unit)
            pass(blur, to, work) { $0.setFragmentTexture(from, index: 0); $0.setFragmentBytes(&way, length: 16, index: 0) }
        }
    }

    private func pass(_ pipeline: MTLRenderPipelineState, _ target: MTLTexture, _ work: MTLCommandBuffer, keep: Bool = false, only parts: [MTLScissorRect]? = nil, under: ((MTLRenderCommandEncoder) -> Void)? = nil, _ set: (MTLRenderCommandEncoder) -> Void) {
        let about = MTLRenderPassDescriptor()
        about.colorAttachments[0].texture = target
        about.colorAttachments[0].loadAction = under != nil ? .dontCare : keep ? .load : .clear
        about.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        about.colorAttachments[0].storeAction = .store
        guard let encoder = work.makeRenderCommandEncoder(descriptor: about) else { return }
        under?(encoder)
        encoder.setRenderPipelineState(pipeline)
        set(encoder)
        if let parts { for part in parts { encoder.setScissorRect(part); encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) } } else { encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        encoder.endEncoding()
    }

    /// Top, bottom, left and right, without overlaps.
    static func border(_ w: Int, _ h: Int) -> [MTLScissorRect]? {
        let deep = Int((reach * Double(h) / 720).rounded(.up))
        guard deep * 2 < min(w, h) else { return nil }
        return [.init(x: 0, y: 0, width: w, height: deep), .init(x: 0, y: h - deep, width: w, height: deep),
                .init(x: 0, y: deep, width: deep, height: h - 2 * deep), .init(x: w - deep, y: deep, width: deep, height: h - 2 * deep)]
    }

    private func small(_ unit: Float) -> [MTLTexture] {
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: max(1, Int((720 * aspect / unit).rounded())), height: Int(720 / unit), mipmapped: false)
        about.usage = [.renderTarget, .shaderRead]
        about.storageMode = .private
        return (0..<2).compactMap { _ in device.makeTexture(descriptor: about) }
    }
}

/// The storyboard drew the tail as 12 stacked pieces. This is the same fade as one smooth curve.
enum LightTail {
    static let core = table { 0.07 + 0.30 * $0 * $0 }
    static let soft = table { min(1, (0.07 + 0.30 * $0 * $0) * 2.1 + 0.04) }

    private static func table(_ strength: (Double) -> Double) -> [Float] {
        // Each piece's length in thousandths of a lap, longest first, and how much light it blocks.
        let pieces = (0..<12).map { i in (length: 300 * pow(1 - Double(i) / 12, 1.7) + 6, depth: -log(1 - min(0.999, strength(Double(i) / 11)))) }
        // Place each step's middle at the end of its piece, then join them up.
        var points = [(at: 330.0, depth: 0.0)], sum = 0.0
        for piece in pieces { points.append((piece.length, sum + piece.depth / 2)); sum += piece.depth }
        points.append((0, sum))
        return (0..<64).map { i in
            let at = Double(i) / 63 * 330
            guard let j = points.indices.dropFirst().first(where: { points[$0].at <= at }) else { return 0 }
            let a = points[j], b = points[j - 1], part = b.at == a.at ? 0 : (at - a.at) / (b.at - a.at)
            return Float(1 - exp(-(a.depth + (b.depth - a.depth) * part)))
        }
    }
}
