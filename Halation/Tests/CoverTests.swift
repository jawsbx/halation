import AppKit
import XCTest
@testable import Halation

private func fixture(_ name: String) throws -> URL { try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "jpg")) }
private func picture(_ url: URL) throws -> CGImage { try XCTUnwrap(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)) }
private func newFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "halation-tests-\(UUID().uuidString)") }
private func painted(_ side: Int = 400, _ draw: (CGContext) -> Void) -> CGImage { let c = Textures.canvas(side, side); draw(c); return c.makeImage()! }
private func data(_ image: CGImage) -> Data { NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])! }

final class ColorPickerTests: XCTestCase {
    private func pick(_ image: CGImage) throws -> AlbumColors { ColorPicker.pick(try XCTUnwrap(Pixels(image, side: 64))) }
    private func parts(_ hex: Int) -> (r: Int, g: Int, b: Int) { (hex >> 16 & 255, hex >> 8 & 255, hex & 255) }

    func testNamesTheColorYouWould() throws {
        let red = parts(try pick(picture(fixture("up"))).glow), blue = parts(try pick(picture(fixture("sea"))).glow), orange = parts(try pick(picture(fixture("bloom"))).glow), purple = parts(try pick(picture(fixture("kiln"))).glow)
        XCTAssertGreaterThan(red.r, 3 * red.g); XCTAssertGreaterThan(red.r, 3 * red.b)
        XCTAssertGreaterThan(blue.b, blue.g + 60); XCTAssertGreaterThan(blue.g, blue.r)
        XCTAssertGreaterThan(orange.r, orange.g + 60); XCTAssertGreaterThan(orange.g, orange.b + 30)
        XCTAssertGreaterThan(purple.b, purple.r + 60); XCTAssertGreaterThan(purple.r, purple.g)
    }

    func testBlackAndWhiteGivesSoftWhite() throws {
        for (dark, light) in [(0.0, 1.0), (0, 0.06), (0.94, 1), (0.3, 0.7)] {
            let colors = try pick(painted { c in
                c.setFillColor(gray: dark, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
                c.setFillColor(gray: light, alpha: 1); c.fillEllipse(in: CGRect(x: 100, y: 100, width: 200, height: 200))
            })
            XCTAssertTrue(colors.isNeutral)
            let c = parts(colors.glow)
            XCTAssertGreaterThan(min(c.r, c.g, c.b), 190)
        }
    }

    /// A small red title on a grey cover is still what you'd name.
    func testSmallVividTitleBeatsLargeDullArea() throws {
        let c = parts(try pick(painted { c in
            c.setFillColor(CGColor(srgbRed: 0.45, green: 0.4, blue: 0.38, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            c.setFillColor(CGColor(srgbRed: 0.9, green: 0.05, blue: 0.08, alpha: 1)); c.fill(CGRect(x: 40, y: 330, width: 200, height: 40))
        }).glow)
        XCTAssertGreaterThan(c.r, 180); XCTAssertLessThan(c.g, 70)
    }
}

final class CutoutTests: XCTestCase {
    private func mask(_ side: Int = 1280, _ inside: (Double, Double) -> Bool) -> Plane {
        var p = Plane(side)
        for y in 0..<side { for x in 0..<side where inside(Double(x), Double(y)) { p.values[y * side + x] = 1 } }
        return p
    }

    func testDistanceIsExact() {
        var m = Mask(40)
        let on = [(3, 4), (30, 9), (17, 35)]
        for (x, y) in on { m.on[y * 40 + x] = true }
        let d = m.distance()
        for y in 0..<40 { for x in 0..<40 {
            let real = on.map { hypot(Double($0.0 - x), Double($0.1 - y)) }.min()!
            XCTAssertEqual(Double(d.values[y * 40 + x]), real, accuracy: 0.001)
        } }
    }

    func testFillsNotchesAndHolesWithoutGrowing() throws {
        let shape = mask { x, y in hypot(x - 640, y - 640) < 400 && !(abs(x - 640) < 20 && y < 640) && hypot(x - 760, y - 760) > 60 }
        let clean = try CutoutMaker.clean(shape)
        XCTAssertTrue(clean.on[400 * 1280 + 640]); XCTAssertTrue(clean.on[760 * 1280 + 760])
        XCTAssertFalse(clean.on[640 * 1280 + 1045]); XCTAssertFalse(clean.on[640 * 1280 + 235])
    }

    func testRejectsWhatIsNotOneClearSubject() {
        func why(_ shape: Plane) -> CutoutMaker.Reject? { do { _ = try CutoutMaker.clean(shape); return nil } catch { return error } }
        XCTAssertEqual(why(Plane()), .nothingFound)
        XCTAssertEqual(why(mask { x, y in hypot(x - 640, y - 640) < 90 }), .tooSmall)
        XCTAssertEqual(why(mask { x, y in x > 40 && y > 40 }), .tooBig)
        XCTAssertEqual(why(mask { x, y in hypot(x - 250, y - 640) < 180 || hypot(x - 1000, y - 640) < 180 }), .inPieces)
        XCTAssertNil(why(mask { x, y in hypot(x - 640, y - 640) < 300 }))
    }

    func testFindsPrintedTitleOnlyWhereThereIsOne() throws {
        for (name, letters) in [("kiln", 4), ("up", 0), ("bloom", 0), ("sea", 0)] {
            let image = try picture(fixture(name)), p = try XCTUnwrap(Pixels(image)), full = try XCTUnwrap(p.image()), (found, cut) = CoverReader.read(full, p)
            XCTAssertNotNil(cut, name)
            XCTAssertEqual(found.cutout?.letters.count, letters, name)
            XCTAssertFalse(try XCTUnwrap(found.cutout).outlines.isEmpty, name)
        }
    }

    func testAdvisoryLabelIsNeverATitle() {
        let subject = Mask(mask { _, y in y > 300 }), box = CGRect(x: 900, y: 1000, width: 300, height: 120)
        XCTAssertEqual(Lettering.pick([.init(text: "PARENTAL ADVISORY", box: box)], subject: subject), [])
        XCTAssertEqual(Lettering.pick([.init(text: "HELLO", box: box)], subject: subject).count, 1)
        XCTAssertEqual(Lettering.pick([.init(text: "HELLO", box: CGRect(x: 900, y: 1000, width: 100, height: 30))], subject: subject), [])
    }

    func testSmallFacesAreIgnoredAndCrowdsUseTheLargest() {
        XCTAssertNil(CoverReader.area(of: [CGRect(x: 0, y: 0, width: 40, height: 40)], side: 1280))
        let two = CoverReader.area(of: [CGRect(x: 100, y: 200, width: 200, height: 200), CGRect(x: 700, y: 260, width: 180, height: 180)], side: 1280)
        XCTAssertEqual(two, CGRect(x: 100, y: 200, width: 780, height: 240))
        let apart = CoverReader.area(of: [CGRect(x: 100, y: 50, width: 200, height: 200), CGRect(x: 700, y: 1000, width: 180, height: 180)], side: 1280)
        XCTAssertEqual(apart, CGRect(x: 100, y: 50, width: 200, height: 200))
    }
}

final class CoverStoreTests: XCTestCase {
    private actor Counter { var urls: [URL] = []; func add(_ url: URL) { urls.append(url) } }

    func testSavesOnceAndComesBackComplete() async throws {
        let folder = newFolder(), count = Counter(), file = try fixture("kiln"), url = URL(string: "https://example.test/a")!
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CoverStore(folder: folder) { await count.add($0); return try Data(contentsOf: file) }
        let first = try await store.load(url)
        XCTAssertNil(first.findings)
        let done = await store.study(first, from: url), again = try await store.load(url), calls = await count.urls.count
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(again.findings, done.findings); XCTAssertEqual(again.colors, first.colors)
        XCTAssertNotNil(again.cutout); XCTAssertEqual(again.findings?.cutout?.letters.count, 4)
    }

    func testBadPictureFails() async {
        let folder = newFolder(), store = CoverStore(folder: folder) { _ in Data("<html>".utf8) }
        do { _ = try await store.load(URL(string: "https://example.test/b")!); XCTFail() } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testOldestIsRemovedFirstAndNothingElse() throws {
        let folder = newFolder(), files = FileManager.default, store = CoverStore(folder: folder, limit: 2500)
        defer { try? files.removeItem(at: folder) }
        let names = (0..<4).map { CoverStore.name("\($0)") }
        for (i, name) in (names + ["albums"]).enumerated() {
            try files.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
            try Data(count: 1000).write(to: folder.appending(path: name).appending(path: "cover"))
            try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(i) * 60 - 9999)], ofItemAtPath: folder.appending(path: name).path)
        }
        store.tidy()
        XCTAssertEqual(Set(try files.contentsOfDirectory(atPath: folder.path)), [names[2], names[3], "albums"])
    }

    /// The first cover is slow. It must never appear on the second song.
    @MainActor func testSkippingQuicklyEndsOnTheRightCover() async throws {
        let folder = newFolder(), file = try fixture("up")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = CoverShelf(store: CoverStore(folder: folder) { url in
            if url.lastPathComponent != "9" { try await Task.sleep(for: .milliseconds(60)) }
            return try Data(contentsOf: file)
        }, finder: OtherCovers(folder: folder) { _ in throw CancellationError() })
        func song(_ i: Int) -> NowPlaying { NowPlaying(id: "spotify:track:\(i)", title: "", artist: "", album: "", albumArtist: "", length: 200, coverURL: URL(string: "https://example.test/\(i)"), state: .playing, position: 0, readAt: 0) }
        for i in 0..<10 { if case .ready = shelf.cover(of: song(i)) { XCTFail() }; try await Task.sleep(for: .milliseconds(15)) }
        for _ in 0..<400 { if case .ready(let art) = shelf.cover(of: song(9)) { XCTAssertEqual(art.key, "https://example.test/9"); return }; try await Task.sleep(for: .milliseconds(10)) }
        XCTFail("never arrived")
    }

    @MainActor func testNoCoverAndOffline() async throws {
        let folder = newFolder(), shelf = CoverShelf(store: CoverStore(folder: folder) { _ in throw URLError(.notConnectedToInternet) }, finder: OtherCovers(folder: folder) { _ in throw CancellationError() })
        var item = NowPlaying(id: "spotify:track:1", title: "", artist: "", album: "", albumArtist: "", length: 200, coverURL: nil, state: .playing, position: 0, readAt: 0)
        if case .none = shelf.cover(of: item) {} else { XCTFail() }
        item.coverURL = URL(string: "https://example.test/1")
        if case .loading = shelf.cover(of: item) {} else { XCTFail() }
        for _ in 0..<100 { if case .none = shelf.cover(of: item) { XCTAssertEqual(shelf.colors(of: item), ColorPicker.noCover); return }; try await Task.sleep(for: .milliseconds(10)) }
        XCTFail("never gave up")
    }
}

final class OtherCoversTests: XCTestCase {
    private actor Server {
        var asked: [(url: URL, at: ContinuousClock.Instant)] = [], busy = 0
        let art: [String: Data]
        init(art: [String: Data], busy: Int = 0) { self.art = art; self.busy = busy }
        func answer(_ url: URL) throws -> Data {
            asked.append((url, .now))
            if url.host() == "coverartarchive.org" { return try art[url.pathComponents[2]] ?? { throw URLError(.fileDoesNotExist) }() }
            if busy > 0 { busy -= 1; throw CoverStore.Failure.badAnswer(503) }
            if url.path().contains("release-group") {
                return Data(#"{"release-groups":[{"id":"wrong","title":"Kiln Songs","artist-credit":[{"name":"Odd Marrow"}]},{"id":"g","title":"KILN (Deluxe Edition)","artist-credit":[{"name":"Odd Marrow"}]}]}"#.utf8)
            }
            let list = art.keys.sorted().map { #"{"id":"\#($0)","status":"Official","country":"\#($0)","media":[{"format":"CD"}],"cover-art-archive":{"front":true}}"# }
            return Data("{\"releases\":[\(list.joined(separator: ","))]}".utf8)
        }
        var requests: [ContinuousClock.Instant] { asked.filter { $0.url.host() == "musicbrainz.org" }.map(\.at) }
    }
    private let album = OtherCovers.Album(artist: "Odd Marrow", title: "Kiln - 2011 Remaster")

    func testKeepsOnlyClearlyDifferentCovers() async throws {
        let folder = newFolder(), kiln = try picture(fixture("kiln"))
        defer { try? FileManager.default.removeItem(at: folder) }
        // The same cover with a sticker, darker, and slightly cropped. Then two real alternates, one of them twice.
        let sticker = painted { c in c.draw(kiln, in: CGRect(x: 0, y: 0, width: 400, height: 400)); c.setFillColor(gray: 1, alpha: 1); c.fillEllipse(in: CGRect(x: 300, y: 20, width: 70, height: 70)) }
        let darker = painted { c in c.draw(kiln, in: CGRect(x: 0, y: 0, width: 400, height: 400)); c.setFillColor(gray: 0, alpha: 0.4); c.fill(CGRect(x: 0, y: 0, width: 400, height: 400)) }
        let cropped = painted { c in c.draw(kiln, in: CGRect(x: -8, y: -8, width: 416, height: 416)) }
        let server = Server(art: ["a": data(sticker), "b": data(darker), "c": data(cropped), "d": try Data(contentsOf: fixture("sea")), "e": try Data(contentsOf: fixture("sea")), "f": try Data(contentsOf: fixture("bloom"))])
        let finder = OtherCovers(folder: folder, gap: .milliseconds(100)) { try await server.answer($0) }
        let found = await finder.find(album, spotify: kiln)
        XCTAssertEqual(found.map { $0.pathComponents[2] }, ["d", "f"])
        XCTAssertTrue(found.allSatisfy { $0.lastPathComponent == "front-1200" })
        let times = await server.requests
        XCTAssertEqual(times.count, 2); XCTAssertGreaterThanOrEqual(times[1] - times[0], .milliseconds(99))
        _ = await finder.find(album, spotify: kiln)
        let after = await server.requests.count
        XCTAssertEqual(after, 2, "the saved answer is used")
    }

    /// A 429-pixel cover looks blurred across a display. Spotify's own cover is used at any size.
    func testSmallOtherCoversAreLeftOut() async throws {
        let folder = newFolder(), small = data(painted(429) { $0.fill(CGRect(x: 0, y: 0, width: 200, height: 429)) }), large = try Data(contentsOf: fixture("sea"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CoverStore(folder: folder) { $0.lastPathComponent == "small" ? small : large }
        for time in ["first", "again"] {
            do { _ = try await store.load(URL(string: "https://example.test/small")!, atLeast: 600); XCTFail(time) } catch CoverStore.Failure.tooSmall {}
            _ = try await store.load(URL(string: "https://example.test/large")!, atLeast: 600)
        }
        _ = try await store.load(URL(string: "https://example.test/small")!)
    }

    func testBusyServerGetsThreeMoreTriesAndIsNotSaved() async throws {
        let folder = newFolder(), kiln = try picture(fixture("kiln")), server = Server(art: [:], busy: 99)
        let finder = OtherCovers(folder: folder, gap: .milliseconds(5)) { try await server.answer($0) }
        let found = await finder.find(album, spotify: kiln), tries = await server.requests.count
        XCTAssertEqual(found, []); XCTAssertEqual(tries, 4)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testNamesAreCleanedBeforeComparing() {
        for (from, to) in [("Kiln (Deluxe Edition)", "Kiln"), ("Kiln [2011 Remaster]", "Kiln"), ("Kiln - Single", "Kiln"), ("Kiln - 2011 Remaster", "Kiln"), ("Kiln (Live)", "Kiln (Live)"), ("(Deluxe)", "(Deluxe)")] { XCTAssertEqual(OtherCovers.clean(from), to) }
        XCTAssertEqual(OtherCovers.plain("Beyoncé & Söhne!"), OtherCovers.plain("beyonce and sohne"))
        XCTAssertNotEqual(OtherCovers.plain("静かな波"), ""); XCTAssertNotEqual(OtherCovers.plain("÷"), "")
    }

    @MainActor func testSwitchedOffSendsNothing() async throws {
        let folder = newFolder(), file = try fixture("up"), server = Server(art: [:]), old = Settings.shared.showsOtherCovers
        defer { Settings.shared.showsOtherCovers = old; try? FileManager.default.removeItem(at: folder) }
        let shelf = CoverShelf(store: CoverStore(folder: folder) { _ in try Data(contentsOf: file) }, finder: OtherCovers(folder: folder) { try await server.answer($0) })
        let item = NowPlaying(id: "spotify:track:1", title: "", artist: "Odd Marrow", album: "Kiln", albumArtist: "Odd Marrow", length: 200, coverURL: URL(string: "https://example.test/1"), state: .playing, position: 0, readAt: 0)
        Settings.shared.showsOtherCovers = false
        for _ in 0..<300 { if case .ready(let art) = shelf.cover(of: item), art.findings != nil { break }; try await Task.sleep(for: .milliseconds(10)) }
        for _ in 0..<460 { XCTAssertTrue(shelf.otherCovers(of: item).isEmpty); try await Task.sleep(for: .milliseconds(10)) }
        let count = await server.asked.count
        XCTAssertEqual(count, 0)
    }
}
