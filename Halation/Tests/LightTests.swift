import Metal
import XCTest
@testable import Halation

final class EdgeLightTests: XCTestCase {
    private var light = EdgeLight(), input = EdgeLight.Input(what: .song(id: "a"), position: 0, length: 200, isPlaying: true)

    @discardableResult private func run(_ seconds: Double, moving: Bool = true, each: (LightLook) -> Void = { _ in }) -> LightLook {
        var look = LightLook()
        for _ in 0..<Int(seconds * 120) {
            if moving, input.isPlaying { input.position = min(input.length, input.position + 1.0 / 120) }
            look = light.step(input, passed: 1.0 / 120); each(look)
        }
        return look
    }

    func testLateColorBlendsWithoutAFade() {
        input.position = 100; input.color = nil
        XCTAssertEqual(run(3).color, .unknown)
        input.color = LightColor(0xFF0000)
        var last = LightColor.unknown
        for _ in 0..<240 {
            let look = light.step(input, passed: 1 / 120)
            XCTAssertGreaterThan(look.strength, 0.99)
            XCTAssertLessThan(abs(look.color.green - last.green), 0.05)
            last = look.color
        }
        XCTAssertEqual(last, LightColor(0xFF0000))
    }

    func testHalfwayIsBottomCentre() {
        input.position = 98; let look = run(2)
        XCTAssertEqual(look.head, 0.5, accuracy: 0.0001)
        XCTAssertEqual(look.reach, 0.5, accuracy: 0.0001)
        XCTAssertEqual(look.strength, 1, accuracy: 0.02)
    }
    func testNeverReachesBehindTheStart() { run(20) { XCTAssertLessThanOrEqual($0.reach, $0.head + 0.0001) } }

    func testSkipTakesTheShorterWayIn400Milliseconds() {
        input.position = 20; run(2)
        input.position = 60
        var last: Float = 0.11, frames = 0
        run(0.45) { if $0.head != Float(self.input.position / 200) { frames += 1 }; XCTAssertGreaterThanOrEqual($0.head, last - 0.0001); last = $0.head }
        XCTAssertEqual(Double(frames) / 120, 0.4, accuracy: 0.03)
        XCTAssertEqual(last, 0.302, accuracy: 0.002)
    }
    func testSkipBackToTheStartFinishesTheLap() {
        input.position = 160; run(2)
        input.position = 0
        var heads: [Float] = [], smallest: Float = 1
        run(0.45) { heads.append($0.head); smallest = min(smallest, $0.reach) }
        XCTAssertTrue(heads.contains { $0 > 0.9 }, "it goes forward past the top, not back through the bottom")
        XCTAssertFalse(heads.contains { $0 > 0.3 && $0 < 0.7 })
        XCTAssertLessThan(smallest, 0.01)
    }
    func testSmallCorrectionsDontSlide() {
        input.position = 50; run(2)
        input.position += 0.3
        XCTAssertEqual(light.step(input, passed: 1.0 / 120).head, Float(input.position / 200), accuracy: 0.0001)
    }
    func testNewSongFadesOutWhereItWasThenInAtItsOwnPlace() {
        input.position = 100; input.color = LightColor(0xFF0000); let before = run(3)
        input.what = .song(id: "b"); input.position = 0; input.color = LightColor(0x0000FF)
        var dimmest: Float = 1, sawNew = false
        run(4) {
            if $0.color == LightColor(0xFF0000) { XCTAssertEqual($0.head, before.head, accuracy: 0.0001); XCTAssertFalse(sawNew) }
            else { if !sawNew { XCTAssertLessThan(dimmest, 0.03) }; sawNew = true; XCTAssertLessThan($0.head, 0.03) }
            dimmest = min(dimmest, $0.strength)
        }
        XCTAssertTrue(sawNew)
    }
    func testTheSameSongAgainIsANewLap() {
        input.position = 198.5; run(1.4)
        input.position = 0
        let look = light.step(input, passed: 1.0 / 120)
        XCTAssertGreaterThan(look.head, 0.99)
        XCTAssertLessThan(run(3).head, 0.02)
    }
    func testPausingRests() {
        input.position = 50; input.beat = 1
        XCTAssertGreaterThan(run(3).beat, 0.99)
        input.isPlaying = false
        let look = run(3)
        XCTAssertLessThan(look.beat, 0.01)
        XCTAssertEqual(look.strength, 0.55, accuracy: 0.01)
        XCTAssertEqual(run(1), look, "a settled light stops changing, so nothing is redrawn")
    }
    func testDriftRestsToo() {
        input.mode = .drift
        XCTAssertNotEqual(run(1).head, run(1).head)
        input.isPlaying = false; let look = run(3)
        XCTAssertEqual(run(1), look)
    }
    func testReduceMotionHasNoBeats() { input.beat = 1; input.reducesMotion = true; XCTAssertEqual(run(3).beat, 0) }
    func testNothingPlayingIsStill() {
        input.what = .nothing; input.length = 0; input.isPlaying = false
        let look = run(3)
        XCTAssertTrue(look.isStill); XCTAssertEqual(look.strength, 0.45, accuracy: 0.01)
    }
    func testUnknownLengthDrifts() { input.length = 0; let look = run(3); XCTAssertEqual(look.reach, 1); XCTAssertEqual(look.trail, 0) }
    func testTailIsSmooth() {
        for tail in [LightTail.core, LightTail.soft] {
            XCTAssertTrue(zip(tail, tail.dropFirst()).allSatisfy { $0 >= $1 })
            XCTAssertLessThan(zip(tail, tail.dropFirst()).map { $0 - $1 }.max()!, 0.13)
            XCTAssertEqual(tail.last, 0)
        }
    }
}

@MainActor final class LightInputTests: XCTestCase {
    func testWaitsForSpotifysFirstAnswer() {
        let model = RoomModel(link: FakeSpotifyLink(songs: []), listensToSound: false)
        XCTAssertNil(model.lightInput())
        model.take(.closed)
        XCTAssertEqual(model.lightInput()?.what, .nothing)
    }
    func testAdvertsRest() {
        let model = RoomModel(link: FakeSpotifyLink(songs: []), listensToSound: false)
        model.take(.item(NowPlaying(id: "spotify:ad:1", title: "", artist: "", album: "", albumArtist: "", length: 30, state: .playing, position: 3, readAt: MacClock.now())))
        XCTAssertEqual(model.lightInput()?.isPlaying, false)
    }
}

final class LightRendererTests: XCTestCase {
    private func picture(_ look: LightLook, _ width: Int = 1280, _ height: Int = 720, corner: Float = 10, name: String? = nil) throws -> [UInt8] {
        let renderer = try LightRenderer(), about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        about.usage = [.renderTarget, .shaderRead]; about.storageMode = .shared
        let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: about)), done = expectation(description: "drawn")
        renderer.draw(look, into: texture, corner: corner) { $0.addCompletedHandler { _ in done.fulfill() } }
        wait(for: [done], timeout: 10)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        if let name, let folder = ProcessInfo.processInfo.environment["SNAPSHOT_FOLDER"] {
            var solid = bytes; for i in stride(from: 3, to: solid.count, by: 4) { solid[i] = 255 }   // over black
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let image = CGContext(data: &solid, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!.makeImage()!
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/light-\(name).png"))
        }
        return bytes
    }
    /// Only the edges are drawn over the room. Nothing may be missing from the middle, or a faint box would show in the dark.
    func testNothingIsCutOffPastTheEdges() throws {
        let renderer = try LightRenderer(), queue = try XCTUnwrap(renderer.device.makeCommandQueue())
        for (w, h, corner) in [(1920, 1080, Float(0)), (3024, 1964, 10)] {
            func draw(_ look: LightLook, whole: Bool) throws -> [UInt8] {
                let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
                about.usage = [.renderTarget, .shaderRead]; about.storageMode = .shared
                let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: about)), work = try XCTUnwrap(queue.makeCommandBuffer())
                var bytes = [UInt8](repeating: 0, count: w * h * 4)
                texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
                renderer.draw(look, into: texture, corner: corner, boost: 1, over: true, whole: whole, work: work)
                work.commit(); work.waitUntilCompleted()
                texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                return bytes
            }
            for isStill in [false, true] {
                let look = LightLook(head: 0.4, reach: 0.4, isStill: isStill, beat: 1, strength: 1, spill: 1.5, color: LightColor(0xFFFFFF))
                let all = try draw(look, whole: true), edges = try draw(look, whole: false)
                var most = 0
                all.withUnsafeBufferPointer { a in edges.withUnsafeBufferPointer { b in for i in 0..<a.count { most = max(most, abs(Int(a[i]) - Int(b[i]))) } } }
                XCTAssertGreaterThan(all.max() ?? 0, 200)
                XCTAssertLessThanOrEqual(most, 1, "\(w) wide, still \(isStill)")
            }
        }
    }

    /// The blurred layers are kept while the light creeps along. That must look the same as drawing them fresh each time.
    func testKeptLayersLookTheSame() throws {
        let kept = try LightRenderer(), queue = try XCTUnwrap(kept.device.makeCommandQueue())
        func draw(_ renderer: LightRenderer, _ look: LightLook) throws -> [UInt8] {
            let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1920, height: 1080, mipmapped: false)
            about.usage = [.renderTarget, .shaderRead]; about.storageMode = .shared
            let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: about)), work = try XCTUnwrap(queue.makeCommandBuffer())
            renderer.draw(look, into: texture, corner: 0, boost: 1, over: false, work: work)
            work.commit(); work.waitUntilCompleted()
            var bytes = [UInt8](repeating: 0, count: 1920 * 1080 * 4)
            texture.getBytes(&bytes, bytesPerRow: 1920 * 4, from: MTLRegionMake2D(0, 0, 1920, 1080), mipmapLevel: 0)
            return bytes
        }
        for i in 0..<24 {
            let look = LightLook(head: 0.4 + Float(i) * 0.000045, reach: 0.4 + Float(i) * 0.000045, beat: 0.5 - Float(i) * 0.007, strength: 1, spill: 1.5, color: LightColor(0xFFFFFF))
            let a = try draw(kept, look)
            guard i % 4 == 3 else { continue }
            let b = try draw(LightRenderer(), look)
            var most = 0
            a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in for i in 0..<a.count { most = max(most, abs(Int(a[i]) - Int(b[i]))) } } }
            XCTAssertLessThanOrEqual(most, 6, "frame \(i)")
        }
    }

    private func look(_ place: Float, beat: Float = 0) -> LightLook { LightLook(head: place, reach: place, beat: beat, strength: 1) }

    func testPictures() throws {
        for place in [0.02, 0.16, 0.17, 0.34, 0.5, 0.98] as [Float] { for beat in [0, 1] as [Float] { _ = try picture(look(place, beat: beat), name: "\(Int((place * 100).rounded()))-\(Int(beat))") } }
        for place in [0.16, 0.17, 0.34] as [Float] { _ = try picture(look(place, beat: 1), corner: 0, name: "square-\(Int((place * 100).rounded()))") }
        _ = try picture(look(0.36, beat: 1), 3024, 1964, name: "macbook")
        _ = try picture(LightLook(isStill: true, strength: 0.45, spill: 0.6, color: .nothingPlaying), name: "still")
        _ = try picture(LightLook(head: 0.1, reach: 1, trail: 0, strength: 1), name: "drift")
    }
    func testHalfwayEndsAtBottomCentre() throws {
        let bytes = try picture(look(0.5)), row = 715 * 1280
        func red(_ x: Int) -> Int { Int(bytes[(row + x) * 4 + 2]) }
        XCTAssertGreaterThan(red(646), 180); XCTAssertLessThan(red(630), 130)
    }
    func testNoLineBehindTheStart() throws {
        let bytes = try picture(look(0.03)), row = 5 * 1280
        XCTAssertLessThan(Int(bytes[(row + 625) * 4 + 1]), 40)
        XCTAssertLessThan(Int(bytes[(row + 500) * 4 + 2]), 6)
    }
    func testTheMiddleStaysBlack() throws {
        let bytes = try picture(look(0.9, beat: 1))
        for x in stride(from: 200, to: 1080, by: 40) { for c in 0..<4 { XCTAssertEqual(bytes[(360 * 1280 + x) * 4 + c], 0) } }
    }
}
