import XCTest
@testable import Halation

final class PolishTests: XCTestCase {
    /// A beat at 1.0 s, watched at 120 frames a second.
    private func litAt(delay: Double) -> Double {
        var late = SoundDelay()
        for i in 0..<240 {
            let t = Double(i) / 120, out = late.step(SoundFrame(beat: t >= 1 ? 1 : 0, beats: t >= 1 ? 1 : 0), at: t, delay: delay)
            if out.beat == 1 { XCTAssertEqual(out.beats, 1); return t }
        }
        return .infinity
    }
    func testBeatWaitsForBluetooth() {
        XCTAssertEqual(litAt(delay: 0.017), 1, accuracy: 0.001, "ordinary speakers aren't held back")
        XCTAssertEqual(litAt(delay: 0.2), 1.18, accuracy: 0.01)
        XCTAssertEqual(litAt(delay: 3), 1.5, accuracy: 0.01, "never more than half a second")
    }
    func testOldSoundIsForgottenAfterAGap() {
        var late = SoundDelay()
        for i in 0..<60 { _ = late.step(SoundFrame(beat: 1, beats: 4), at: Double(i) / 60, delay: 0.2) }
        XCTAssertEqual(late.step(SoundFrame(beat: 1, beats: 9), at: 30, delay: 0.2).beat, 0)
        XCTAssertEqual(late.step(SoundFrame(beat: 1, beats: 9), at: 30, delay: 0.01).beat, 1, "switching back to speakers is instant")
    }
    func testPace() {
        func pick(_ words: Bool = false, sinceBeat: Double = 60, hears: Bool = true, fading: Bool = false, unchanged: Double = 0, quiet: Double = 0) -> Pace { .pick(wordsMove: words, sinceBeat: sinceBeat, isFading: fading, unchanged: unchanged, hears: hears, quiet: quiet) }
        XCTAssertEqual(pick(true, quiet: 60), .full); XCTAssertEqual(pick(sinceBeat: 0.7), .full, "between two beats"); XCTAssertEqual(pick(hears: false, quiet: 60), .calm, "beat off isn't the same as quiet"); XCTAssertEqual(pick(fading: true, quiet: 60), .full)
        XCTAssertEqual(pick(), .calm); XCTAssertEqual(pick(quiet: 5), .still); XCTAssertEqual(pick(unchanged: 2), .still)
        XCTAssertEqual(Pace.calm.rate(120), 60); XCTAssertEqual(Pace.calm.rate(110), 55); XCTAssertEqual(Pace.still.rate(110), 27.5); XCTAssertEqual(Pace.still.rate(120), 30); XCTAssertEqual(Pace.calm.rate(60), 60); XCTAssertEqual(Pace.full.rate(110), 110)
    }

    // MARK: Drawing only what has moved

    private func look(_ head: Float, beat: Float = 0) -> LightLook { LightLook(head: head, reach: head, beat: beat, strength: 1) }

    /// A three-minute song at 120 frames a second on the MacBook. Skipped frames must never let the light fall more than a pixel behind.
    func testLightStaysWithinAPixel() {
        let lap = 2 * 720 * (3024.0 / 1964 + 1), pixel = 720.0 / 1964
        var drawn: LightLook?, count = 0
        for i in 0..<1200 {
            let now = look(Float(0.3 + Double(i) / 120 / 180))
            if Redraw.light(drawn, now, width: 3024, height: 1964) { drawn = now; count += 1 }
            XCTAssertLessThan(Double(abs(now.head - drawn!.head)) * lap, pixel * 0.61)
        }
        XCTAssertGreaterThanOrEqual(count, 580, "about 60 a second"); XCTAssertLessThan(count, 650)
    }
    func testLightNeverSkipsWhatShows() {
        func shows(_ change: (inout LightLook) -> Void) -> Bool { var new = look(0.4, beat: 0.3); let old = new; change(&new); return Redraw.light(old, new, width: 1920, height: 1080) }
        XCTAssertTrue(Redraw.light(nil, look(0), width: 1920, height: 1080))
        XCTAssertFalse(shows { _ in })
        XCTAssertTrue(shows { $0.beat = 1 }); XCTAssertTrue(shows { $0.beat = 0.29 }); XCTAssertTrue(shows { $0.strength = 0.99 }); XCTAssertTrue(shows { $0.color = .init(0) })
        XCTAssertTrue(shows { $0.isStill = true }); XCTAssertTrue(shows { $0.trail = 0 }); XCTAssertTrue(shows { $0.reach = 0.41 }); XCTAssertTrue(shows { $0.spill = 0.9 })
        XCTAssertFalse(Redraw.light(LightLook(head: 0.99999, reach: 1, trail: 0), LightLook(head: 0.00001, reach: 1, trail: 0), width: 1920, height: 1080), "crossing the top is a small move")
    }
    func testRoomSlowsOnlyForDrift() {
        let layout = RoomLayout(pixels: CGSize(width: 1920, height: 1080)), old = RoomFrame(layout: layout)
        func isFast(_ change: (inout RoomFrame) -> Void) -> Bool { var new = old; change(&new); return Redraw.roomWait(old, new) < 1 / 60.0 }
        XCTAssertTrue(Redraw.roomWait(nil, old) < 1 / 60.0)
        XCTAssertFalse(isFast { $0.time = 1; $0.step = 10; $0.drawing = 2 }); XCTAssertFalse(isFast { $0.beat = 0.05 }); XCTAssertFalse(isFast { $0.pan = 0.1 })
        XCTAssertTrue(isFast { $0.beat = 1 }); XCTAssertTrue(isFast { $0.pan = 1 }); XCTAssertTrue(isFast { $0.shown = 0.5 }); XCTAssertTrue(isFast { $0.art = 0.5 }); XCTAssertTrue(isFast { $0.scrap = 0.5 }); XCTAssertTrue(isFast { $0.rest = 0.5 })
        XCTAssertTrue(isFast { $0.scene = .words }); XCTAssertTrue(isFast { $0.layout = RoomLayout(pixels: CGSize(width: 1280, height: 720)) })
    }
    /// Every frame of a sung line, in all three styles: what's on screen is never visibly behind, and it ends exactly right.
    func testWordsAreNeverVisiblyBehind() throws {
        let text = "[00:01.00] leave the door open\n[00:03.00] and the light on\n[00:05.00] for me"
        let sheet = try XCTUnwrap(LyricSheet(LyricsReader.lrc(text), length: 20))
        for style in LyricStyle.allCases {
            var shown: [LineLook] = [], drawn = 0
            for i in 0..<2000 {
                let now = sheet.lines(at: Double(i) / 120, style: style, isCalm: false)
                if Redraw.words(shown, now) { shown = now; drawn += 1 }
                XCTAssertEqual(shown.count, now.count)
                for (a, b) in zip(shown, now) {
                    XCTAssertEqual(a.up, b.up, accuracy: 0.0011); XCTAssertEqual(a.opacity, b.opacity, accuracy: 0.0041)
                    for (c, d) in zip(a.words, b.words) { XCTAssertEqual(c.lift, d.lift, accuracy: 0.11); XCTAssertEqual(c.bright, d.bright, accuracy: 0.0041); if d.blur == 0 { XCTAssertEqual(c.blur, 0) }; if d.opacity == 1 { XCTAssertEqual(c.opacity, 1) } }
                }
            }
            XCTAssertGreaterThan(drawn, 100, style.rawValue); XCTAssertLessThan(drawn, 1200, style.rawValue)
        }
    }
}
