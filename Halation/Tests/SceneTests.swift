import XCTest
@testable import Halation

final class ScenePlanTests: XCTestCase {
    /// Phrases of two seconds, starting at each time.
    private func sheet(_ starts: Double...) -> LyricSheet { LyricSheet(timing: .words, phrases: starts.map { Phrase(words: [LyricWord(text: "leave", start: $0, end: $0 + 1), LyricWord(text: "it", start: $0 + 1, end: $0 + 2)]) }) }
    private func steps(_ sheet: LyricSheet?, _ length: Double) -> [String] { ScenePlan(sheet, length: length).steps.map { "\($0.scene.rawValue) \((($0.start * 10).rounded()) / 10)" } }

    func testLongIntro() { XCTAssertEqual(steps(sheet(30, 33, 36), 40), ["Cover 0.0", "Words 27.6"]) }
    func testSingingStartsAtOnce() {
        let plan = ScenePlan(sheet(1, 4, 7), length: 12)
        XCTAssertEqual(plan.steps, [.init(start: 0, scene: .words)]); XCTAssertEqual(plan.scrap(at: 0), 1); XCTAssertEqual(plan.scrap(at: 5.4), 1); XCTAssertEqual(plan.scrap(at: 6), 0)
        XCTAssertEqual(ScenePlan(sheet(7.5), length: 12).scrapUntil, 7.5, "the title waits for the first word"); XCTAssertNil(ScenePlan(sheet(8.5), length: 12).scrapUntil)
    }
    func testSolos() {
        XCTAssertEqual(steps(sheet(20, 50, 53), 58), ["Cover 0.0", "Words 17.6", "Collage 27.0", "Words 47.6"])
        XCTAssertEqual(steps(sheet(20, 35.9), 40), ["Cover 0.0", "Words 17.6"], "too short to be worth it")
        XCTAssertEqual(steps(sheet(20), 60), ["Cover 0.0", "Words 17.6", "Collage 27.0"], "a long ending")
    }
    func testNoLyrics() {
        XCTAssertEqual(steps(nil, 180), ["Cover 0.0", "Collage 30.0", "Cover 75.0", "Collage 105.0", "Cover 150.0"]); XCTAssertEqual(steps(nil, 35), ["Cover 0.0"]); XCTAssertGreaterThan(steps(nil, 0).count, 10)
        XCTAssertEqual(ScenePlan.coverOnly.scene(at: 500), .cover)
    }

    /// Hundreds of invented songs. Every scene lasts long enough, and somebody singing is always in Words.
    func testEveryRuleOnManySongs() {
        for seed in 0..<400 {
            var at = Hand.roll(seed) * 25, k = 0, starts: [Double] = []
            while at < 180 { k += 1; starts.append(at); let r = Hand.roll(seed * 97 + k); at += 2 + (r > 0.85 ? r * 30 : r * 5) }
            let sheet = LyricSheet(timing: .words, phrases: starts.map { Phrase(words: [LyricWord(text: "a", start: $0, end: $0 + 2)]) }), plan = ScenePlan(sheet, length: 200)
            for (a, b) in zip(plan.steps, plan.steps.dropFirst()) { XCTAssertGreaterThanOrEqual(b.start - a.start, ScenePlan.fade + ScenePlan.hold); XCTAssertNotEqual(a.scene, b.scene) }
            for start in starts { for t in [start, start + 1, start + 1.99] { XCTAssertEqual(plan.scene(at: t), .words, "\(seed) \(t)") }; if start > 8.4 { XCTAssertEqual(plan.scene(at: start - 2.3), .words) } }
            for step in stride(from: 0.0, to: 200, by: 0.5) {
                guard plan.coverWait(at: step, in: plan.scene(at: step), isAuto: true, sheet: sheet) != nil else { continue }
                XCTAssertGreaterThanOrEqual(step, 30)
                if plan.scene(at: step) == .words { XCTAssertFalse(starts.contains { $0 < step + 3.4 && $0 + 2 > step }, "a line is up, \(seed) \(step)") }
            }
        }
    }

    func testOtherCoverWaits() {
        let song = sheet(20, 25, 50, 53), plan = ScenePlan(song, length: 200)
        XCTAssertNil(plan.coverWait(at: 29, in: .collage, isAuto: true, sheet: song), "not in the first 30 seconds")
        XCTAssertEqual(plan.coverWait(at: 38, in: .collage, isAuto: true, sheet: song), 30); XCTAssertNil(plan.coverWait(at: 191, in: .collage, isAuto: true, sheet: song), "the song is ending"); XCTAssertNil(plan.coverWait(at: 44, in: .collage, isAuto: true, sheet: song), "about to change")
        XCTAssertNil(plan.coverWait(at: 51, in: .words, isAuto: true, sheet: song)); XCTAssertEqual(plan.coverWait(at: 51, in: .cover, isAuto: false, sheet: song), 45, "no words on screen in your own scene")
    }

    func testNewSongWaitsBrieflyForItsWords() {
        let one = RoomContent.song(id: "1", title: "", artist: ""), two = RoomContent.song(id: "2", title: "", artist: "")
        var wait = WordsWait()
        XCTAssertFalse(wait.step(one, isLooking: false, passed: 1))
        for _ in 0..<17 { XCTAssertTrue(wait.step(two, isLooking: true, passed: 0.1)) }
        XCTAssertFalse(wait.step(two, isLooking: false, passed: 0.1), "goes on as soon as they're found")
        for _ in 0..<14 { _ = wait.step(two, isLooking: true, passed: 0.1) }
        XCTAssertFalse(wait.step(two, isLooking: true, passed: 0.1), "never waits longer than 3 seconds"); XCTAssertTrue(wait.step(one, isLooking: true, passed: 0.1))
    }

    func testShortCollagesOpenOnTheFace() {
        var art = ArtShape(nil), layout = RoomLayout(pixels: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(RoomLayout.panLead(art, left: 6), 0)
        art.hasCutout = true; art.titleBox = CGRect(x: 60, y: 60, width: 1160, height: 260); art.face = CGRect(x: 480, y: 620, width: 300, height: 360); art.box = CGRect(x: 60, y: 60, width: 1160, height: 1220)
        XCTAssertEqual(RoomLayout.panLead(art, left: 13), 0); XCTAssertEqual(RoomLayout.panLead(art, left: 11), RoomLayout.faceReached)
        for pixels in [CGSize(width: 1920, height: 1080), CGSize(width: 3024, height: 1964)] {
            layout = RoomLayout(pixels: pixels)
            func bottom(_ t: Double) -> Double { layout.pan(art, time: t, since: t) + layout.height }
            let face = art.face!.maxY * layout.full
            XCTAssertGreaterThanOrEqual(bottom(RoomLayout.faceReached), face); XCTAssertGreaterThanOrEqual(bottom(RoomLayout.faceDone), face)
        }
    }

    /// Pressing every scene button as fast as you like never swaps a picture you can see.
    func testMashingTheButtons() {
        var director = RoomDirector(), last = 1.0, swaps = 0
        func press(_ scene: RoomScene, _ seconds: Double) {
            for _ in 0..<Int(seconds * 120) {
                let before = director.fade.value, swapped = director.step(.init(content: .song(id: "1", title: "", artist: ""), scene: scene, art: nil), art: nil, passed: 1 / 120, isReady: { _ in true })
                if swapped, swaps > 0 { XCTAssertLessThan(before, 0.02) }
                if swapped { swaps += 1 } else { XCTAssertLessThan(abs(director.fade.value - last), 0.05) }
                last = director.fade.value
            }
        }
        press(.cover, 4)
        for i in 0..<60 { press(RoomScene.allCases[Int(Hand.roll(i) * 2.99)], 0.05 + Hand.roll(i + 99) * 0.3) }
        press(.collage, 5)
        XCTAssertEqual(director.shown?.scene, .collage); XCTAssertEqual(director.fade.value, 1); XCTAssertGreaterThan(director.settled, 1)
    }
}

@MainActor final class SceneChoiceTests: XCTestCase {
    private func until(_ done: () -> Bool) async throws { for _ in 0..<400 { if done() { return }; try await Task.sleep(for: .milliseconds(5)) }; XCTFail("timed out") }

    func testFollowsTheSongUntilYouChoose() async throws {
        let songs = ["track:1", "track:2", "ad:3"].map { FakeSpotifyLink.Song(id: "spotify:\($0)", title: "Kiln", artist: "Odd Marrow", album: "", albumArtist: "", length: 200, cover: nil) }
        // Only the first song has words, and they start at once.
        let text = "[00:01.00] leave the door", shelf = LyricShelf(wait: .zero, saved: { .init(choices: $0.id.hasSuffix("1") ? [.init(record: 1, timing: .lines, isLRC: true, text: text)] : []) }, find: { _ in .init() })
        let link = FakeSpotifyLink(songs: songs), model = RoomModel(link: link, listensToSound: false, lyrics: shelf)
        func isOn(_ i: Int) -> Bool { model.isOn(songs[i].id) }
        model.start(); defer { model.stop() }
        try await until { isOn(0) && shelf.sheet != nil }
        XCTAssertEqual(model.scene, .words); XCTAssertNotNil(model.plan.scrapUntil)
        model.choice = .collage; XCTAssertEqual(model.scene, .collage)
        link.send(.next); try await until { isOn(1) }; XCTAssertEqual(model.scene, .collage, "your choice stays for the next song")
        model.choice = nil; XCTAssertEqual(model.scene, .cover)
        link.send(.next); try await until { isOn(2) }; XCTAssertEqual(model.plan, .coverOnly, "adverts stay on the cover")
    }
}
