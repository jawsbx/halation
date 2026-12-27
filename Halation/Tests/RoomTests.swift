import AppKit
import SwiftUI
import XCTest
@testable import Halation

final class DirectorTests: XCTestCase {
    private var director = RoomDirector()
    private let a = CoverArt.paper
    private func art(_ key: String, studied: Bool = true) -> CoverArt { CoverArt(key: key, picture: a.picture, soft: a.soft, colors: a.colors, findings: studied ? CoverFindings() : nil) }
    private func show(_ song: String, _ art: String?, _ scene: RoomScene = .cover) -> RoomDirector.Showing { .init(content: .song(id: song, title: song, artist: ""), scene: scene, art: art) }

    @discardableResult private func run(_ wanted: RoomDirector.Showing, _ art: CoverArt?, _ seconds: Double, ready: Bool = true, _ each: (RoomDirector) -> Void = { _ in }) -> Int {
        var swaps = 0
        for _ in 0..<Int(seconds * 120) { if director.step(wanted, art: art, passed: 1 / 120, isReady: { _ in ready }) { swaps += 1 }; each(director) }
        return swaps
    }

    func testSongChangeSwapsOnlyWhileInvisible() {
        run(show("1", "x"), art("x"), 3)
        XCTAssertEqual(director.fade.value, 1)
        var before = director.shown, last = 1.0, took = 0.0
        run(show("2", "y"), art("y"), 4) { d in
            if d.shown != before { XCTAssertLessThan(last, 0.02); before = d.shown }
            XCTAssertLessThan(abs(d.fade.value - last), 0.05)
            last = d.fade.value; if last < 0.98 || d.shown?.art == "x" { took += 1 / 120 }
        }
        XCTAssertEqual(director.shown, show("2", "y")); XCTAssertEqual(last, 1, accuracy: 0.01)
        XCTAssertEqual(took, 2.9, accuracy: 0.4)
    }

    func testChangingYourMindTurnsAround() {
        run(show("1", "x"), art("x"), 3)
        run(show("2", "y"), art("y"), 0.4)
        let half = director.fade.value
        XCTAssertLessThan(half, 0.9); XCTAssertGreaterThan(half, 0.05)
        XCTAssertEqual(run(show("1", "x"), art("x"), 3), 0)
        XCTAssertEqual(director.fade.value, 1)
    }

    func testSkippingTenSongsShowsOnlyTheLast() {
        run(show("0", "0"), art("0"), 3)
        var seen = Set<String>()
        for i in 1...10 { run(show("\(i)", "\(i)"), art("\(i)"), i == 10 ? 4 : 0.1) { seen.insert($0.shown!.art!) } }
        XCTAssertEqual(seen, ["0", "10"])
    }

    func testCoverArrivesUnderItsTitle() {
        run(show("1", nil), nil, 4)
        XCTAssertEqual(director.fade.value, 1); XCTAssertEqual(director.artFade.value, 0)
        run(show("1", "x"), art("x"), 0.1)
        XCTAssertLessThan(director.artFade.value, 0.2)
        run(show("1", "x"), art("x"), 3) { XCTAssertEqual($0.fade.value, 1) }
        XCTAssertEqual(director.artFade.value, 1)
    }

    func testLateCutoutNeverPopsIn() {
        run(show("1", "x"), art("x", studied: false), 3)
        XCTAssertEqual(run(show("1", "x"), art("x"), 3) { XCTAssertNil($0.art?.findings) }, 0)
        run(show("1", "x", .collage), art("x"), 4)
        XCTAssertNotNil(director.art?.findings)
    }

    func testWaitsForPicturesToBeDrawn() {
        run(show("1", "x"), art("x"), 3)
        XCTAssertEqual(run(show("2", "y"), art("y"), 5, ready: false), 0)
        XCTAssertLessThan(director.fade.value, 0.02)
        XCTAssertEqual(run(show("2", "y"), art("y"), 3), 1)
    }

    func testOtherCoversTakeTurns() {
        var turns = CoverTurns()
        func at(_ seconds: Int, _ others: [String], song: String = "1", playing: Bool = true, wait: TimeInterval? = 45) -> String? { var out: String?; for _ in 0..<seconds * 10 { out = turns.step(song: song, others: others, isPlaying: playing, passed: 0.1, wait: wait) }; return out }
        XCTAssertNil(at(40, ["p", "q"]))
        XCTAssertNil(at(300, ["p", "q"], playing: false)); XCTAssertNil(at(60, ["p", "q"], wait: nil), "never at a bad moment"); turns.reset(); XCTAssertNil(at(40, ["p", "q"]))
        XCTAssertEqual(at(10, ["p", "q"]), "p"); XCTAssertEqual(at(45, ["p", "q"]), "q")
        XCTAssertNil(at(1, ["p"]), "hidden while showing")
        XCTAssertNil(at(1, ["p", "q"], song: "2"), "a new song opens on Spotify's cover")
        XCTAssertNil(at(200, []))
    }

    func testRingsFollowEverySecondBeatAndStopInSilence() {
        var maker = RingMaker(), time = 0.0, most = 0, last: [MarksFrame.Ring] = []
        for i in 0..<1200 { time += 1 / 60; last = maker.step(beats: Int(time * 92 / 60), time: time); most = max(most, last.count); if i > 600 { XCTAssertGreaterThan(last.count, 2) } }
        XCTAssertEqual(most, 4); XCTAssertTrue(last.allSatisfy { (0...1).contains($0.age) })
        for _ in 0..<400 { time += 1 / 60; last = maker.step(beats: 30, time: time) }
        XCTAssertEqual(last, [])
    }
}

final class LayoutTests: XCTestCase {
    private let shapes = [CGSize(width: 1920, height: 1080), CGSize(width: 3024, height: 1964), CGSize(width: 3440, height: 1440), CGSize(width: 1280, height: 960)]
    private func box(_ r: CGRect, _ n: Int = 6) -> [CGPoint] { (0..<n).flatMap { i in let k = Double(i) / Double(n); return [CGPoint(x: r.minX + r.width * k, y: r.minY), CGPoint(x: r.maxX, y: r.minY + r.height * k), CGPoint(x: r.maxX - r.width * k, y: r.maxY), CGPoint(x: r.minX, y: r.maxY - r.height * k)] } }

    func testDesignSizeIsExact() {
        let l = RoomLayout(pixels: CGSize(width: 1920, height: 1080)), p = l.print(ArtShape(nil))
        XCTAssertEqual(l.width, 1280, accuracy: 0.001); XCTAssertEqual(l.scale, 1.5); XCTAssertEqual(l.tear, 604, accuracy: 0.001)
        XCTAssertEqual(p, CGRect(x: 560, y: 0, width: 720, height: 720))
    }

    /// Wherever the title and face are, both get their moment on screen, on every display shape.
    func testTitleAndFaceBothGetTheirMoment() {
        for size in shapes { let l = RoomLayout(pixels: size); for i in 0..<300 {
            func r(_ k: Int, _ a: Double, _ b: Double) -> Double { a + (b - a) * Hand.roll(i * 11 + k) }
            let title = CGRect(x: 60, y: r(1, 10, 260), width: 1100, height: r(2, 80, 300)), faceY = r(3, title.maxY - 60, 720), face = CGRect(x: 500, y: faceY, width: 300, height: r(4, 60, 320))
            let subject = CGRect(x: 200, y: max(0, faceY - 120), width: 800, height: 1270 - max(0, faceY - 120)), titled = i % 2 == 0
            var found = CoverFindings(cutout: Cutout(outlines: [box(subject)], letters: titled ? [box(title)] : [], center: CGPoint(x: 600, y: 800), edges: .init(top: false, right: false, bottom: true, left: false)), face: face)
            if i % 5 == 1 { found.cutout = nil }
            let art = ArtShape(found)
            var sawTitle = false, sawFace = false, always = true
            for t in stride(from: 0.0, to: 40, by: 0.1) {
                let pan = l.pan(art, time: t, since: t), k = l.full
                XCTAssertGreaterThanOrEqual(pan, -0.001); XCTAssertLessThanOrEqual(pan, max(0, 1280 * k - l.height) + 0.001)
                let faceShows = face.minY * k - pan >= -1 && (face.maxY + face.height * 0.2) * k - pan <= l.height + 1
                if faceShows { sawFace = true } else { always = false }
                if title.minY * k - pan >= -1, title.maxY * k - pan <= l.height + 1 { sawTitle = true }
            }
            XCTAssertTrue(sawFace, "\(size) \(i)")
            if art.hasTitle { XCTAssertTrue(sawTitle, "\(size) \(i)") } else if face.height * 1.2 * l.full < l.height - 90 { XCTAssertTrue(always, "\(size) \(i)") }
        } }
    }

    func testPrintedTitleIsNeverCroppedAtTheRight() {
        for size in shapes {
            let l = RoomLayout(pixels: size), art = ArtShape(CoverFindings(cutout: Cutout(outlines: [box(CGRect(x: 200, y: 200, width: 800, height: 1000))], letters: [box(CGRect(x: 20, y: 40, width: 1230, height: 260))], center: CGPoint(x: 600, y: 700), edges: .init(top: false, right: false, bottom: true, left: false))))
            for scene in RoomScene.allCases { let at = l.place(art, scene, pan: 0); XCTAssertLessThanOrEqual(at.x + 1250 * at.scale, l.width, "\(size) \(scene)") }
        }
    }

    /// A close-up can be taller than the screen. In a tight one the eyes are only about 15% down the face, and the clock must not cover them.
    func testCloseUpsKeepTheirEyes() {
        for size in shapes { for top in stride(from: -20.0, through: 500, by: 65) { for tall in stride(from: 400.0, through: 1000, by: 75) where top + tall <= 1280 {
            let l = RoomLayout(pixels: size), face = CGRect(x: 100, y: top, width: tall, height: tall), art = ArtShape(CoverFindings(face: face))
            for t in stride(from: 0.0, through: 40, by: 0.5) {
                let eyes = (top + tall * 0.15) * l.full - l.pan(art, time: t, since: t)
                XCTAssertTrue(eyes > 20 && eyes < l.height - 20, "\(size) top \(top) tall \(tall) eyes \(eyes)")
                if 100 * l.full < 170, eyes > l.clockTop, eyes < l.clockTop + 48 { XCTAssertTrue(l.clockIsLow(art), "\(size) top \(top) tall \(tall)") }
            }
        } } }
    }

    /// With no cut-out in front, marks must stay off a face by themselves.
    func testNoMarkCrossesAFace() throws {
        for size in shapes.prefix(3) { let l = RoomLayout(pixels: size), scale = 1.0; for (i, face) in [CGRect(x: 60, y: 40, width: 500, height: 420), CGRect(x: 700, y: 60, width: 500, height: 500), CGRect(x: 120, y: 700, width: 500, height: 400), CGRect(x: 760, y: 760, width: 500, height: 480)].enumerated() {
            let art = ArtShape(CoverFindings(face: face))
            for scene in [RoomScene.cover, .collage] { for step in 0..<6 {
                var m = MarksFrame(); m.scene = scene; m.step = step; m.beat = 1; m.beatNumber = step; m.rings = [.init(number: 1, age: 0.4)]
                m.pan = scene == .collage ? l.pan(art, time: Double(step) * 5, since: 0) : 0
                let c = CollageArtist.canvas(l.width, l.height, scale)
                CollageArtist.marks(c, l, m, art, RoomColors(ColorPicker.noCover))
                let k = scene == .cover ? l.height / 1280 : l.full, left = scene == .cover ? l.print(art).minX : 0
                let area = CGRect(x: left + face.minX * k, y: face.minY * k - m.pan, width: face.width * k, height: face.height * k)
                // The chalk line beside the tear sits on the dark side, left of the print.
                let edge = scene == .cover ? l.tear + 24 : 0, bytes = c.data!.assumingMemoryBound(to: UInt8.self)
                for y in max(0, Int(area.minY))..<min(c.height, Int(area.maxY)) { for x in max(Int(edge), Int(area.minX))..<min(c.width, Int(area.maxX)) where bytes[y * c.bytesPerRow + x * 4 + 3] > 8 { return XCTFail("\(size) face \(i) \(scene) at \(x), \(y)") } }
            } }
        } }
    }

    func testChalkLineRestsStraightInSilence() {
        let l = RoomLayout(pixels: CGSize(width: 1280, height: 720))
        func spread(_ level: Float) -> Double {
            var m = MarksFrame(); m.bands = [Float](repeating: level, count: 24)
            let c = CollageArtist.canvas(l.width, l.height, 1); CollageArtist.marks(c, l, m, ArtShape(nil), RoomColors(ColorPicker.noCover))
            let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
            return (20..<700).map { y in let on = (480..<600).filter { bytes[y * c.bytesPerRow + $0 * 4 + 3] > 100 }; return on.isEmpty ? 0 : abs(Double(on.reduce(0, +)) / Double(on.count) - (l.edge(Double(y)) - 52)) }.max()!
        }
        XCTAssertLessThan(spread(0), 2.5); XCTAssertGreaterThan(spread(1), 12)
    }
}

/// Draws whole screens to pictures, for checking by eye. `COVER_FOLDER` adds real covers that never belong in the project.
@MainActor final class RoomPictureTests: XCTestCase {
    private static func screen(_ renderer: RoomRenderer, _ content: RoomContent, _ art: CoverArt?, _ scene: RoomScene, _ size: CGSize, time: Double = 8, rest: Double = 0, lines: [LineLook] = [], scrap: Double = 0, note: Double = 0, controls: Controls? = nil) throws -> (image: CGImage, milliseconds: Double) {
        var key = Stage.Key(art: art?.key, isStudied: true, scene: scene, width: Int(RoomRenderer.roomSize(size).width), height: Int(RoomRenderer.roomSize(size).height), amount: 1, glow: art?.colors.glow ?? 0, accent: art?.colors.accent ?? 0, isNeutral: art?.colors.isNeutral ?? false, isPale: art?.colors.isPale ?? false)
        let words = RoomWords()
        if case .song(_, let title, let artist) = content { words.labelWidth = RoomPainter.labelWidth(title, artist); if scene == .collage || scrap > 0 { key.labelWidth = words.labelWidth } }
        let stage = Stage(key, art, renderer)
        var f = RoomFrame(layout: stage.layout), m = MarksFrame()
        f.scrap = scrap; f.scene = scene; f.shape = stage.shape; f.shown = 1; f.time = time; f.rest = rest; f.step = Int(time * 10)
        f.picture = stage.picture; f.cut = stage.cut; f.label = stage.label; f.pan = scene == .collage ? stage.layout.pan(stage.shape, time: time, since: time) : 0
        if let art { f.base = [.init(soft: try XCTUnwrap(renderer.picture(art.soft)), weight: 1)] }
        m.scene = scene; m.step = f.step; m.pan = f.pan; m.rest = rest; m.bands = SoundFrame.pretend(time).bands; m.rings = [.init(number: 1, age: 0.6), .init(number: 2, age: 0.35), .init(number: 3, age: 0.1)]
        f.drawing = m.drawing; f.front = stage.front.isEmpty ? nil : stage.front[m.drawing]
        if art != nil { f.back = MarksCanvas(renderer.device, stage.layout)?.draw(m, stage.shape, stage.colors) }
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false)
        about.usage = .renderTarget; about.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: about)), done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var cost = 0.0
        let glow = art.map { LightColor($0.colors.glow) } ?? .nothingPlaying
        renderer.draw(f, content.isSong ? LightLook(head: 0.36, reach: 0.36, beat: 0.5, strength: Float(1 - 0.45 * rest), color: glow) : LightLook(isStill: true, strength: 0.45, spill: 0.6, color: glow), into: target, corner: size.width > 2000 ? 10 : 0, finish: { work in
            work.addCompletedHandler { cost = ($0.gpuEndTime - $0.gpuStartTime) * 1000; done.signal() }
        })
        done.wait()
        let w = target.width, h = target.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        target.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let room = try XCTUnwrap(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)?.makeImage())
        words.note = note; words.isBarShown = controls?.isShown == true; words.content = content; words.scene = scene; words.opacity = 1; words.isPaper = art?.isPaper == true; words.shape = stage.shape; words.isPaused = rest > 0; words.scrap = scrap; words.rest = rest; words.lines = lines; words.title = lines.isEmpty ? 1 : 0; if let art { words.glow = Color(cgColor: RoomColors.color(art.colors.glow)) }
        let text = ImageRenderer(content: ZStack { Image(room, scale: 1, label: Text("")); RoomText(words: words); if let controls { ControlsView(controls: controls, words: words) } }.frame(width: size.width, height: size.height))
        return (try XCTUnwrap(text.cgImage), cost)
    }
    private static let folder = ProcessInfo.processInfo.environment["SNAPSHOT_FOLDER"]
    private static func save(_ image: CGImage, _ name: String) throws {
        guard let folder else { return }
        try NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.88])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).jpg"))
    }
    private static func ready(_ file: URL) async throws -> CoverArt {
        let folder = FileManager.default.temporaryDirectory.appending(path: "halation-pictures-\(UUID().uuidString)"), store = CoverStore(folder: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        return await store.study(try await store.load(file), from: file)
    }

    func testEveryState() async throws {
        let renderer = try RoomRenderer(), sceptre = CGSize(width: 1920, height: 1080), mac = CGSize(width: 3024, height: 1964)
        let kiln = try await Self.ready(XCTUnwrap(Bundle.main.url(forResource: "kiln", withExtension: "jpg"))), up = try await Self.ready(XCTUnwrap(Bundle.main.url(forResource: "up", withExtension: "jpg")))
        let short = RoomContent.song(id: "1", title: "Soft Heat", artist: "Odd Marrow"), long = RoomContent.song(id: "2", title: "A Very Long Song Title That Has to Wrap Onto Several Lines (feat. Someone Else) [Remastered]", artist: "Paper Lanterns, Glass Harbour & Friends")
        for scene in RoomScene.allCases { for (size, tag) in [(sceptre, ""), (mac, "-mac")] {
            try Self.save(Self.screen(renderer, short, kiln, scene, size).image, "kiln-\(scene.rawValue)\(tag)")
            try Self.save(Self.screen(renderer, long, up, scene, size).image, "long-\(scene.rawValue)\(tag)")
            try Self.save(Self.screen(renderer, short, .paper, scene, size).image, "paper-\(scene.rawValue)\(tag)")
        } }
        try Self.save(Self.screen(renderer, short, kiln, .cover, sceptre, rest: 1).image, "paused")
        try Self.save(Self.screen(renderer, short, nil, .cover, sceptre).image, "loading")
        try Self.save(Self.screen(renderer, .song(id: "3", title: "Advert", artist: ""), .paper, .cover, sceptre, rest: 0).image, "advert")
        try Self.save(Self.screen(renderer, .message(title: "Spotify isn’t open", help: "Open it and play something. The room lights up by itself."), nil, .cover, sceptre).image, "closed")
        try Self.save(Self.screen(renderer, short, up, .cover, sceptre, note: 1).image, "note")
    }

    /// The bar, the Tune panel, every message and every step of setup, at both sizes.
    func testControlsOnScreen() async throws {
        let renderer = try RoomRenderer(), kiln = try await Self.ready(XCTUnwrap(Bundle.main.url(forResource: "kiln", withExtension: "jpg")))
        let song = RoomContent.song(id: "1", title: "Soft Heat", artist: "Odd Marrow"), displays = [Display(id: "a", name: "Built-in Retina Display", isBuiltIn: true, frame: .zero), Display(id: "b", name: "Sceptre F27", isBuiltIn: false, frame: .zero)]
        for (size, tag) in [(CGSize(width: 1920, height: 1080), ""), (CGSize(width: 3024, height: 1964), "-mac")] {
            func made(_ state: SpotifyState?, setup: Bool = false, _ change: (Controls) -> Void = { _ in }) throws -> Controls {
                let store = try XCTUnwrap(UserDefaults(suiteName: "halation-pictures")); store.removePersistentDomain(forName: "halation-pictures")
                let model = RoomModel(link: FakeSpotifyLink(songs: []), listensToSound: false, settings: Settings(store: store), needsSetup: setup)
                model.take(state ?? .item(NowPlaying(id: "1", title: "Soft Heat", artist: "Odd Marrow", album: "", albumArtist: "", length: 214, state: .playing, position: 64, readAt: MacClock.now())))
                let controls = Controls(model: model); controls.hasVoiceOver = { false }; controls.displays = displays; controls.displayID = "b"
                change(controls); controls.check(); return controls
            }
            try Self.save(Self.screen(renderer, song, kiln, .cover, size, controls: made(nil) { $0.touch() }).image, "bar\(tag)")
            try Self.save(Self.screen(renderer, song, kiln, .collage, size, controls: made(nil) { $0.tab(back: false); $0.tab(back: false) }).image, "bar-focus\(tag)")
            try Self.save(Self.screen(renderer, song, kiln, .words, size, controls: made(nil) { $0.toggleTune(); $0.tab(back: false); $0.tab(back: false) }).image, "tune\(tag)")
            try Self.save(Self.screen(renderer, song, kiln, .cover, size, controls: made(nil) { $0.model.pretendBeatState = .silent; $0.toggleTune() }).image, "tune-nobeat\(tag)")
            for (name, state) in [("closed", SpotifyState.closed), ("missing", .missing), ("notasked", .notAsked), ("asking", .asking), ("refused", .refused), ("nothing", .nothing)] {
                let controls = try made(state)
                try Self.save(Self.screen(renderer, XCTUnwrap(controls.model.roomInput(passed: 0)?.wanted.content), nil, .cover, size, controls: controls).image, "state-\(name)\(tag)")
            }
            for (name, state, beat, asks) in [("1", SpotifyState.closed, SoundState.off, false), ("2", .notAsked, .off, false), ("3", .nothing, .off, false), ("4", .nothing, .off, true), ("5", .nothing, .silent, true)] {
                let controls = try made(state, setup: true) { $0.model.pretendBeatState = beat; if asks { $0.press(.allowAudio) } }
                try Self.save(Self.screen(renderer, .setup, nil, .cover, size, controls: controls).image, "setup-\(name)\(tag)")
            }
        }
    }

    /// Invented words, in every size, with the line before them.
    func testWordsOnScreen() async throws {
        let renderer = try RoomRenderer(), kiln = try await Self.ready(XCTUnwrap(Bundle.main.url(forResource: "kiln", withExtension: "jpg"))), up = try await Self.ready(XCTUnwrap(Bundle.main.url(forResource: "up", withExtension: "jpg")))
        // A word every second, the last one held for two.
        func phrase(_ text: String, _ size: PhraseSize = .normal, from: Double, joined: Bool = false) -> Phrase { let w = text.split(separator: " "); return Phrase(words: w.enumerated().map { LyricWord(text: String($1), start: from + Double($0) * 0.5, end: from + Double($0) * 0.5 + ($0 == w.count - 1 ? 2 : 0.5), endIsKnown: true, joinsNext: joined && $0 < w.count - 1) }, size: size) }
        let song = RoomContent.song(id: "1", title: "Soft Heat", artist: "Odd Marrow")
        for (art, name, size) in [(kiln, "scrap-kiln", CGSize(width: 1920, height: 1080)), (.paper, "scrap-paper", CGSize(width: 1920, height: 1080)), (up, "scrap-mac", CGSize(width: 3024, height: 1964))] { try Self.save(Self.screen(renderer, song, art, .words, size, lines: LyricSheet(timing: .words, phrases: [phrase("leave the door", from: 1)]).lines(at: 2, style: .rise, isCalm: false), scrap: 1).image, "lyric-\(name)") }
        func sheet(_ a: Phrase, _ b: Phrase) -> LyricSheet { LyricSheet(timing: .words, phrases: [a, b]) }
        let plain = sheet(phrase("leave the door", from: 0), phrase("the way it glows", from: 3)), held = sheet(phrase("open", .short, from: 1), phrase("glowing", .held, from: 3)), dense = sheet(phrase("夜の 海で", from: 1, joined: true), phrase("静かな 波が 歌って いる", from: 3, joined: true))
        let long = sheet(phrase("WWWWWW MMMMMM WWWWWW", from: 1), phrase("extraordinarily incomprehensible", from: 3)), arabic = sheet(phrase("في البحر", from: 1), phrase("نور هادئ في البحر", from: 3)), spanish = sheet(phrase("¿dónde está?", from: 1), phrase("la montaña sueña", from: 3))
        func save(_ name: String, _ sheet: LyricSheet, _ t: Double, _ style: LyricStyle = .rise, calm: Bool = false) throws {
            for (art, tag, size) in [(kiln, "kiln", CGSize(width: 1920, height: 1080)), (up, "up-mac", CGSize(width: 3024, height: 1964))] { try Self.save(Self.screen(renderer, song, art, .words, size, lines: sheet.lines(at: t, style: style, isCalm: calm)).image, "lyric-\(name)-\(tag)") }
        }
        for style in LyricStyle.allCases { for (i, t) in [2.96, 3.02, 3.12, 3.3, 3.62].enumerated() { try save("\(style.rawValue)\(i)", plain, t, style) } }
        for (i, t) in [3.2, 3.7, 4.6, 5.5].enumerated() { try save("held\(i)", held, t) }
        try save("dense", dense, 4.1); try save("densesweep", dense, 4.2, .sweep); try save("long", long, 3.8); try save("arabic", arabic, 3.72, .sweep); try save("spanish", spanish, 4.1); try save("calm", plain, 3.1, calm: true)
    }

    func testRealCovers() async throws {
        guard let place = ProcessInfo.processInfo.environment["COVER_FOLDER"] else { return }
        let renderer = try RoomRenderer(), files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: place), includingPropertiesForKeys: nil).filter { ["jpg", "png"].contains($0.pathExtension) }
        // Sung, being sung and an old line, all at once.
        let sheet = LyricSheet(timing: .words, phrases: [Phrase(words: [LyricWord(text: "leave the door", start: 0, end: 0.8)]), Phrase(words: [("the", 1.0), ("way", 1.3), ("it", 1.6), ("glows", 1.9)].map { LyricWord(text: $0, start: $1, end: $1 + 0.3) })])
        for file in files {
            let art = try await Self.ready(file), name = file.deletingPathExtension().lastPathComponent
            for (scene, time) in [(RoomScene.cover, 8.0), (.words, 8), (.collage, 1), (.collage, 12)] { try Self.save(Self.screen(renderer, .song(id: name, title: "Song Title", artist: "The Artist"), art, scene, CGSize(width: 1920, height: 1080), time: time, lines: scene == .words ? sheet.lines(at: 2.1, style: .rise, isCalm: false) : []).image, "real-\(name)-\(scene.rawValue)\(Int(time))") }
        }
    }
}
